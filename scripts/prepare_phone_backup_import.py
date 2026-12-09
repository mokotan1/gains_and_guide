"""Prepare bounded, idempotent Supabase SQL imports from a verified local backup.

Payloads stay in private_backups. This script makes no network requests.
Read an individual query using --query <filename>; orchestrators should forward
that output to Supabase without printing the personal payload to chat.
"""

from __future__ import annotations

import argparse
import base64
import gzip
import hashlib
import json
from pathlib import Path
import re
import uuid


def digest(value: bytes) -> str:
    return hashlib.sha256(value).hexdigest()


def encoded_json(value) -> str:
    data = json.dumps(value, ensure_ascii=False, allow_nan=False, separators=(",", ":")).encode("utf-8")
    return "convert_from(decode('" + base64.b64encode(data).decode("ascii") + "','base64'),'UTF8')::jsonb"


def prepare(directory: Path) -> dict:
    manifest = json.loads((directory / "manifest.json").read_text(encoding="utf-8"))
    backup_id = str(uuid.UUID(manifest["backup_id"]))
    compressed = (directory / "gains_v5.db.gz").read_bytes()
    if digest(compressed) != manifest["gzip_sha256"]:
        raise ValueError("Local gzip hash differs from the verified manifest")
    if digest(gzip.decompress(compressed)) != manifest["database_sha256"]:
        raise ValueError("Compressed database does not match the verified SQLite snapshot")
    rows_file = directory / "database-rows.json"
    if digest(rows_file.read_bytes()) != manifest["rows_sha256"]:
        raise ValueError("Local row export changed after verification")
    tables = json.loads(rows_file.read_text(encoding="utf-8"))["tables"]
    # The exact full DB above contains catalogs too. Queryable imports contain
    # personal records/settings; never confuse catalog size with workout counts.
    excluded = {"android_metadata", "exercise_catalog", "cardio_catalog"}
    records = []
    table_hashes = {}
    for table in tables:
        name = table["name"]
        if name in excluded:
            continue
        hashes = []
        for index, row in enumerate(table["rows"]):
            row_json = json.dumps(row, ensure_ascii=False, allow_nan=False, sort_keys=True, separators=(",", ":"))
            row_hash = digest(row_json.encode("utf-8"))
            hashes.append(f"{index}:{row_hash}\n")
            records.append({"table_name": name, "row_index": index, "row_json": row_json, "row_sha256": row_hash})
        table_hashes[name] = {"rows": len(hashes), "sha256": digest("".join(hashes).encode("utf-8"))}
    manifest["queryable_tables"] = table_hashes
    manifest["compression"] = "gzip"
    chunk_size = 9_000
    parts = [compressed[start:start + chunk_size] for start in range(0, len(compressed), chunk_size)]
    queries = directory / "import-queries"
    queries.mkdir(exist_ok=True)
    queries_to_write = []
    queries_to_write.append(("000_manifest.sql", f"""
insert into app_private.device_backups
(id,source_app,source_schema_version,source_database_sha256,compressed_sha256,compressed_bytes,expected_chunks,expected_records,manifest)
values ('{backup_id}','{manifest['package']}',{manifest['schema_version']},'{manifest['database_sha256']}',
'{manifest['gzip_sha256']}',{len(compressed)},{len(parts)},{len(records)},{encoded_json(manifest)})
on conflict (id) do nothing;
select id,status,expected_chunks,expected_records from app_private.device_backups where id='{backup_id}';
"""))
    for index, part in enumerate(parts):
        body = base64.b64encode(part).decode("ascii")
        queries_to_write.append((f"{index + 1:03d}_blob.sql", f"""
insert into app_private.device_backup_chunks (backup_id,chunk_index,content,chunk_sha256)
values ('{backup_id}',{index},decode('{body}','base64'),'{digest(part)}')
on conflict (backup_id,chunk_index) do nothing;
select {index} as uploaded_chunk;
"""))
    # Bound row query size as well. Large individual rows are retained verbatim.
    batches, current = [], []
    for record in records:
        candidate = current + [record]
        if current and len(encoded_json(candidate)) > 14_000:
            batches.append(current)
            current = []
        current.append(record)
    if current:
        batches.append(current)
    for index, batch in enumerate(batches):
        queries_to_write.append((f"{len(parts) + index + 1:03d}_rows.sql", f"""
insert into app_private.device_backup_records (backup_id,table_name,row_index,row_json,row_sha256)
select '{backup_id}',r.table_name,r.row_index,r.row_json,r.row_sha256
from jsonb_to_recordset({encoded_json(batch)}) as r(table_name text,row_index integer,row_json text,row_sha256 text)
on conflict (backup_id,table_name,row_index) do nothing;
select {index} as uploaded_record_batch;
"""))
    # Verify the exact gzip bytes and every original row value before marking
    # complete; a partial upload remains explicitly incomplete.
    verification = f"""
with chunk_summary as (
  select count(*)::int as chunks,coalesce(sum(octet_length(content)),0) as bytes,
    min(chunk_index) as first_chunk,max(chunk_index) as last_chunk,
    encode(sha256(decode(string_agg(encode(content,'hex'),'' order by chunk_index),'hex')),'hex') as sha256
  from app_private.device_backup_chunks where backup_id='{backup_id}'
), actual_tables as (
  select table_name,count(*)::int as rows,
    encode(sha256(convert_to(string_agg(row_index::text||':'||row_sha256||chr(10),'' order by row_index),'UTF8')),'hex') as sha256
  from app_private.device_backup_records where backup_id='{backup_id}' group by table_name
), expected_tables as (
  select key as table_name,(value->>'rows')::int as rows,value->>'sha256' as sha256
  from app_private.device_backups b,jsonb_each(b.manifest->'queryable_tables') where b.id='{backup_id}'
), matching as (
  select b.id from app_private.device_backups b cross join chunk_summary c
  where b.id='{backup_id}' and c.chunks=b.expected_chunks and c.bytes=b.compressed_bytes
    and c.first_chunk=0 and c.last_chunk=b.expected_chunks-1 and c.sha256=b.compressed_sha256
    and (select count(*) from app_private.device_backup_records where backup_id=b.id)=b.expected_records
    and not exists (
      select 1 from expected_tables e full outer join actual_tables a using(table_name)
      where (e.rows>0 and (a.rows is distinct from e.rows or a.sha256 is distinct from e.sha256))
         or e.table_name is null
    )
)
update app_private.device_backups set status='verified',verified_at=coalesce(verified_at,now())
where id in (select id from matching);
select id,status,expected_records,expected_chunks,compressed_bytes,source_database_sha256,verified_at
from app_private.device_backups where id='{backup_id}';
select table_name,count(*)::int as imported_rows from app_private.device_backup_records
where backup_id='{backup_id}' group by table_name order by table_name;
"""
    queries_to_write.append(("999_verify.sql", verification))
    for name, query in queries_to_write:
        (queries / name).write_text(query.strip() + "\n", encoding="utf-8")
    summary = {"backup_id": backup_id, "query_directory": str(queries), "records": len(records),
               "blob_chunks": len(parts), "row_batches": len(batches),
               "queries": [name for name, _ in queries_to_write],
               "max_query_bytes": max(len(query.encode("utf-8")) for _, query in queries_to_write),
               "table_rows": {name: value["rows"] for name, value in table_hashes.items()},
               "database_sha256": manifest["database_sha256"], "gzip_sha256": manifest["gzip_sha256"]}
    (directory / "import-plan.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")
    return summary


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--query")
    args = parser.parse_args()
    directory = args.directory.resolve(strict=True)
    if args.query:
        if not re.fullmatch(r"[0-9]{3}_[a-z]+\.sql", args.query):
            parser.error("Invalid query filename")
        print((directory / "import-queries" / args.query).read_text(encoding="utf-8"), end="")
    else:
        print(json.dumps(prepare(directory)))


if __name__ == "__main__":
    main()
