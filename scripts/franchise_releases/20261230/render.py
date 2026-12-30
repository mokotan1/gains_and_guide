#!/usr/bin/env python3
"""Offline check and optional render for franchise release 20261230 (Salady)."""

from __future__ import annotations

import argparse
import base64
import binascii
import hashlib
import json
import math
import re
import sys
import zlib
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parent
MENUS_PATH = ROOT / "menus.json"
APPLY_TEMPLATE = ROOT / "apply.sql.in"
ROLLBACK_TEMPLATE = ROOT / "rollback.sql.in"

EXPECTED_RID_LO = 358533
EXPECTED_RID_HI = 358664
EXPECTED_COUNT = EXPECTED_RID_HI - EXPECTED_RID_LO + 1
CODE_RE = re.compile(r"^KR-[a-f0-9]{20}$")
BRANDS = frozenset({"샐러디", "샐러디&샌드위치"})
SOURCE_DATE = "2026-12-30"
URL_NEEDLE = "https://salady.com/pdf/nutrition.pdf?ver=261215#page="
PLACEHOLDER = "__MENUS__"

APPLY_SHA256 = (
    "96ba5439befe4343021d057a1d5611c651a4bb5d80be46a0ab0ce549353c4c79"
)
ROLLBACK_SHA256 = (
    "eeab4a1d314dcb9cf5266cb4498998897f797934b8f3220ec75c554f5e0ff26f"
)

NUTRIENT_MAX_BYTES = 48_000


def _fail(msg: str) -> None:
    print(msg, file=sys.stderr)
    raise SystemExit(1)


def load_menus() -> list[dict[str, Any]]:
    try:
        raw = json.loads(
            MENUS_PATH.read_text(encoding="utf-8"),
        )
    except (OSError, json.JSONDecodeError) as exc:
        _fail(f"menus.json: {exc}")
    if not isinstance(raw, list):
        _fail("menus.json: top-level value must be a JSON array")
    return raw


def decode_nutrients_z(value: str, *, rid: int) -> None:
    if not isinstance(value, str) or not value:
        _fail(f"rid {rid}: nutrients_z must be a non-empty string")
    try:
        compressed = base64.b64decode(value, validate=True)
    except (ValueError, binascii.Error) as exc:
        _fail(f"rid {rid}: nutrients_z base64: {exc}")
    try:
        decoder = zlib.decompressobj()
        blob = decoder.decompress(compressed, NUTRIENT_MAX_BYTES + 1)
        if not decoder.eof or decoder.unused_data:
            _fail(f"rid {rid}: invalid or oversized compressed payload")
    except zlib.error as exc:
        _fail(f"rid {rid}: nutrients_z zlib: {exc}")
    if len(blob) > NUTRIENT_MAX_BYTES:
        _fail(f"rid {rid}: nutrients_z payload too large")
    try:
        parsed = json.loads(blob.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        _fail(f"rid {rid}: nutrients_z JSON: {exc}")
    if not isinstance(parsed, dict):
        _fail(f"rid {rid}: nutrients_z must decode to a JSON object")


def validate_menus(menus: list[dict[str, Any]]) -> None:
    if len(menus) != EXPECTED_COUNT:
        _fail(f"expected {EXPECTED_COUNT} menus, got {len(menus)}")

    rids: list[int] = []
    codes: list[str] = []
    search_names: list[str] = []

    for idx, row in enumerate(menus):
        if not isinstance(row, dict):
            _fail(f"menus[{idx}]: entry must be an object")
        rid = row.get("rid")
        if not isinstance(rid, int) or not (EXPECTED_RID_LO <= rid <= EXPECTED_RID_HI):
            _fail(f"menus[{idx}]: rid must be int in [{EXPECTED_RID_LO}, {EXPECTED_RID_HI}]")
        rids.append(rid)

        code = row.get("code")
        if not isinstance(code, str) or not CODE_RE.fullmatch(code):
            _fail(f"rid {rid}: invalid code")
        codes.append(code)

        manufacturer = row.get("manufacturer")
        if manufacturer not in BRANDS:
            _fail(f"rid {rid}: invalid manufacturer")

        search_alias = row.get("search_alias")
        search_name = row.get("search_name")
        if not isinstance(search_alias, str) or not search_alias:
            _fail(f"rid {rid}: invalid search_alias")
        if not isinstance(search_name, str) or not search_name:
            _fail(f"rid {rid}: invalid search_name")
        expected_search = f"{manufacturer}{search_alias}"
        if search_name != expected_search:
            _fail(f"rid {rid}: search_name must equal manufacturer+search_alias")
        search_names.append(search_name)

        basis = row.get("basis")
        portion = row.get("portion")
        if not isinstance(basis, (int, float)) or not isinstance(portion, (int, float)):
            _fail(f"rid {rid}: basis and portion must be numbers")
        if not math.isfinite(basis) or not math.isfinite(portion) or basis <= 0:
            _fail(f"rid {rid}: basis must be finite and positive")
        if basis != portion:
            _fail(f"rid {rid}: basis must equal portion")

        kcal = row.get("kcal")
        if not isinstance(kcal, (int, float)) or not math.isfinite(kcal) or kcal < 0:
            _fail(f"rid {rid}: kcal must be finite and >= 0")

        if row.get("unit") != "g":
            _fail(f"rid {rid}: unit must be g")

        if row.get("source_date") != SOURCE_DATE:
            _fail(f"rid {rid}: source_date must be {SOURCE_DATE}")

        evidence = row.get("evidence")
        if not isinstance(evidence, str) or URL_NEEDLE not in evidence:
            _fail(f"rid {rid}: evidence must contain source URL")

        decode_nutrients_z(row.get("nutrients_z"), rid=rid)

    if len(set(rids)) != EXPECTED_COUNT:
        _fail("rid values must be unique")
    if set(rids) != set(range(EXPECTED_RID_LO, EXPECTED_RID_HI + 1)):
        _fail("rid values must cover the full contiguous range")

    if len(set(codes)) != EXPECTED_COUNT:
        _fail("code values must be unique")
    if len(set(search_names)) != EXPECTED_COUNT:
        _fail("search_name values must be unique")


def menus_payload(menus: list[dict[str, Any]]) -> str:
    payload = json.dumps(
        menus,
        ensure_ascii=False,
        separators=(",", ":"),
        allow_nan=False,
    )
    if "$" in payload:
        _fail("rendered menu JSON must not contain dollar-sign delimiters")
    return payload


def read_template(path: Path) -> str:
    try:
        text = path.read_text(encoding="utf-8")
    except OSError as exc:
        _fail(f"{path.name}: {exc}")
    count = text.count(PLACEHOLDER)
    if count != 1:
        _fail(f"{path.name}: expected exactly one {PLACEHOLDER}, found {count}")
    return text


def render_sql(path: Path, payload: str, expected_sha256: str) -> bytes:
    # read_text normalizes line endings. Recreate the original Windows SQL bytes
    # regardless of the local Git checkout's newline settings.
    text = read_template(path).replace(PLACEHOLDER, payload, 1)
    body = text.replace("\n", "\r\n").encode("utf-8")
    if hashlib.sha256(body).hexdigest() != expected_sha256:
        _fail(f"{path.name}: rendered SQL differs from the verified release")
    return body


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, help="write SQL into a new directory")
    args = parser.parse_args()
    menus = load_menus()
    validate_menus(menus)
    payload = menus_payload(menus)
    apply = render_sql(APPLY_TEMPLATE, payload, APPLY_SHA256)
    rollback = render_sql(ROLLBACK_TEMPLATE, payload, ROLLBACK_SHA256)
    if args.output is not None:
        try:
            args.output.mkdir(parents=True, exist_ok=False)
            for name, body in (("apply.sql", apply), ("rollback.sql", rollback)):
                with (args.output / name).open("xb") as stream:
                    stream.write(body)
        except OSError as exc:
            _fail(f"cannot write new SQL bundle: {exc}")
    print(f"OK: {len(menus)} menus validated, both SQL digests match")


if __name__ == "__main__":
    main()
