"""Copy an authorized debuggable Android app's SQLite DB without changing it.

Uses binary ADB output, then SQLite's backup API to include any WAL contents.
Device data stays in the git-ignored private_backups directory.
"""

from __future__ import annotations

import argparse
import base64
import datetime as dt
import gzip
import hashlib
import json
from pathlib import Path
import re
import sqlite3
import subprocess
import tarfile
import uuid


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def quote_identifier(value: str) -> str:
    return '"' + value.replace('"', '""') + '"'


def json_value(value):
    return {"$binary_base64": base64.b64encode(value).decode("ascii")} if isinstance(value, bytes) else value


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--adb", required=True, type=Path)
    parser.add_argument("--serial", required=True)
    parser.add_argument("--package", default="com.example.gains_and_guide")
    parser.add_argument("--database", default="gains_v5.db")
    parser.add_argument("--output-root", type=Path, default=Path("private_backups"))
    args = parser.parse_args()
    if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_.]+", args.package):
        parser.error("Invalid Android package name")
    if Path(args.database).name != args.database:
        parser.error("Database must be a filename")

    adb = [str(args.adb.resolve()), "-s", args.serial]

    def run(*command: str) -> str:
        result = subprocess.run(adb + list(command), capture_output=True, check=True)
        return result.stdout.decode("utf-8", errors="replace").strip()

    run("shell", "run-as", args.package, "ls", "databases/" + args.database)
    package_info = run("shell", "dumpsys", "package", args.package)
    model = run("shell", "getprop", "ro.product.model")
    backup_id = str(uuid.uuid4())
    created_at = dt.datetime.now(dt.timezone.utc).isoformat()
    directory = args.output_root.resolve() / ("phone-" + backup_id)
    directory.mkdir(parents=True, exist_ok=False)

    # Stop writes before copying the main database and possible WAL/journal files.
    # This stops the process; it does not clear or replace any application data.
    run("shell", "am", "force-stop", "--user", "0", args.package)
    archive = directory / "original-databases.tar"
    with archive.open("xb") as output:
        result = subprocess.run(
            adb + ["exec-out", "run-as", args.package, "tar", "-cf", "-", "databases"],
            stdout=output, stderr=subprocess.PIPE,
        )
    if result.returncode:
        raise RuntimeError("ADB database copy failed: " + result.stderr.decode("utf-8", errors="replace"))

    extracted = directory / "original"
    extracted.mkdir()
    with tarfile.open(archive, "r:") as source:
        for member in source.getmembers():
            target = (extracted / member.name).resolve()
            if not target.is_relative_to(extracted) or not (member.isdir() or member.isfile()):
                raise RuntimeError("Unexpected archive entry")
            if member.isdir():
                target.mkdir(parents=True, exist_ok=True)
            else:
                target.parent.mkdir(parents=True, exist_ok=True)
                with source.extractfile(member) as content, target.open("xb") as output:
                    output.write(content.read())

    original = extracted / "databases" / args.database
    database = directory / args.database
    with sqlite3.connect(original.as_uri() + "?mode=ro", uri=True) as source:
        if source.execute("PRAGMA quick_check").fetchall() != [("ok",)]:
            raise RuntimeError("Source SQLite integrity check failed")
        with sqlite3.connect(database) as destination:
            source.backup(destination)

    tables = []
    user_ids = set()
    with sqlite3.connect(database.as_uri() + "?mode=ro", uri=True) as db:
        db.row_factory = sqlite3.Row
        if [row[0] for row in db.execute("PRAGMA integrity_check")] != ["ok"]:
            raise RuntimeError("Copied SQLite integrity check failed")
        schema_version = db.execute("PRAGMA user_version").fetchone()[0]
        schema = db.execute("SELECT name,sql FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name").fetchall()
        for table in schema:
            name = table["name"]
            columns = [dict(row) for row in db.execute("PRAGMA table_info(" + quote_identifier(name) + ")")]
            rows = [{key: json_value(value) for key, value in dict(row).items()}
                    for row in db.execute("SELECT * FROM " + quote_identifier(name))]
            user_ids.update(str(row["user_id"]) for row in rows if row.get("user_id") is not None)
            tables.append({"name": name, "sql": table["sql"], "columns": columns, "row_count": len(rows), "rows": rows})
        foreign_key_issues = len(db.execute("PRAGMA foreign_key_check").fetchall())

    compressed = directory / (args.database + ".gz")
    compressed.write_bytes(gzip.compress(database.read_bytes(), mtime=0))
    portable = directory / "database-rows.json"
    portable.write_text(json.dumps({"schema_version": schema_version, "tables": tables}, ensure_ascii=False, allow_nan=False), encoding="utf-8")
    manifest = {
        "backup_id": backup_id, "created_at": created_at,
        "package": args.package, "device_model": model,
        "version": [line.strip() for line in package_info.splitlines()
                    if "versionCode=" in line or "versionName=" in line],
        "schema_version": schema_version,
        "database_sha256": sha256(database), "original_database_sha256": sha256(original),
        "archive_sha256": sha256(archive), "gzip_sha256": sha256(compressed),
        "database_bytes": database.stat().st_size, "gzip_bytes": compressed.stat().st_size,
        "rows_sha256": sha256(portable), "foreign_key_issue_count": foreign_key_issues,
        "source_user_ids": sorted(user_ids),
        "tables": {table["name"]: table["row_count"] for table in tables},
        "integrity_check": "ok",
    }
    (directory / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
    # Keep values/identifiers out of logs; the private manifest contains full provenance.
    print(json.dumps({"directory": str(directory), "backup_id": backup_id,
                      "schema_version": schema_version, "integrity_check": "ok",
                      "database_bytes": manifest["database_bytes"], "gzip_bytes": manifest["gzip_bytes"],
                      "tables": manifest["tables"]}, ensure_ascii=False))


if __name__ == "__main__":
    main()
