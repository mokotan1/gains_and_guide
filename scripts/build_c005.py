"""Join the pinned public C005 snapshot to the bundled MFDS food catalog.

Only public data is used. The output contains no API keys or scan history.
"""
import argparse
from collections import Counter, defaultdict
from contextlib import closing
import csv
from dataclasses import dataclass
import gzip
import hashlib
import json
from pathlib import Path
import re
import sqlite3
import unicodedata
from urllib.request import urlopen

from mfds_snapshot import DATABASE, ROOT, snapshot

COMMIT = "9bec006fb77920c6d5b98e34a1ed4bdd8c29b185"
ARCHIVE = f"https://raw.githubusercontent.com/softm/foodhannun/{COMMIT}/data/collection/C005/"
MANIFEST_SHA = "06b884321999a5e25b39a954862d00c054119a5ef36659397fd10fa5a3c98bc2"
PROCESSED = ROOT / "outputs/mfds-sheets-20261208/processed-source-1.csv"


def verified_file(folder, filename, digest, offline=False):
    path = folder / filename
    if not path.exists():
        if offline:
            raise FileNotFoundError(path)
        with urlopen(ARCHIVE + filename, timeout=60) as response:
            body = response.read(2_000_000)
        if hashlib.sha256(body).hexdigest() != digest:
            raise ValueError(f"Download hash mismatch: {filename}")
        path.write_bytes(body)
    if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
        raise ValueError(f"Cached file hash mismatch: {filename}")
    return path


def read_archive(folder, offline=False):
    manifest = json.loads(verified_file(folder, "status.json", MANIFEST_SHA, offline).read_bytes())
    total = 0
    for block in manifest["chunks"]:
        path = verified_file(folder, block["path"], block["sha256"], offline)
        with gzip.open(path, "rt", encoding="utf-8") as stream:
            count = 0
            for line in stream:
                yield json.loads(line)
                count += 1
        if count != block["count"]:
            raise ValueError(f"Truncated block: {path}")
        total += count
    if total != manifest["sourceTotal"]:
        raise ValueError("Unexpected C005 count")


def gtin14(raw):
    code = (raw or "").strip()
    if not re.fullmatch(r"[0-9]{8}|[0-9]{12,14}", code) or not int(code):
        return None
    check = sum(int(n) * (3 if i % 2 else 1) for i, n in enumerate(reversed(code)))
    return None if check % 10 else code.zfill(14)


def normalized(name):
    return re.sub(r"\s+", "", unicodedata.normalize("NFKC", name or "").casefold())


def resolve(records, foods):
    reports = {r[0] for r in records}
    if len(reports) != 1:
        return "ambiguous", None, None
    report = next(iter(reports))
    report = report if re.fullmatch(r"[0-9]{1,32}", report) else None
    candidates = foods.get(report, [])
    names = {name for _, name, active in records if active}
    if len(candidates) > 1 or len(names) > 1:
        return "ambiguous", report, None
    if not candidates or not names:
        return "incomplete", report, None
    code, name = candidates[0]
    if not name or name not in names:
        return "ambiguous", report, None
    return "found", report, code


def product_name(value):
    # Preserve decimals, ranges, strengths, flavours, quantities and plus signs.
    value = normalized(value).replace("\ufeff", "").replace("’", "'")
    value = re.sub(r"(?<![0-9.])100%(?![0-9])", "100", value)
    value = re.sub(r"(?<=[가-힣a-z])[.-](?=[가-힣a-z])", "", value)
    return re.sub(r"(?<![0-9])[,·]|[,·](?![0-9])|[!()\[\]_]", "", value)


def company(value):
    # Keep factory names and locations. Do not group different subcontractors.
    return re.sub(r"주식회사|\(주\)|유한회사|\(유\)", "", normalized(value))


def report_numbers(raw):
    if not re.fullmatch(r"[0-9]{10,20}(?:/[0-9]{10,20})*", raw):
        return ()
    return tuple(sorted(set(raw.split("/"))))


@dataclass(frozen=True)
class Record:
    report: str
    name: str
    maker: str
    end: str
    closed: str
    category: str

    @property
    def active(self):
        return not (self.end or self.closed)


@dataclass(frozen=True)
class Food:
    code: str
    report: str
    name: str
    maker: str
    profile: bytes
    usable: bool


def identity(row):
    return product_name(row.name), company(row.maker)


def original_reason(rows, direct):
    ids = {r.report for r in rows}
    if len(ids) > 1:
        return "multiple_reports"
    foods = direct.get(next(iter(ids)), ())
    live = [r for r in rows if r.active]
    if len(foods) > 1:
        return "multiple_foods"
    if len({normalized(r.name) for r in live}) > 1:
        return "multiple_names"
    if not live:
        return "inactive_with_food" if foods else "inactive_without_food"
    return "name_mismatch" if foods else "missing_report_link"


def reconcile(rows, by_report):
    """Return a representative report/code only when all live links agree.

    A group consisting entirely of expired rows is for offline review only.
    """
    active = [r for r in rows if r.active]
    key = identity(rows[0])
    if any(v in ("", "해당없음", "미상", "없음", "-") for v in key):
        return None
    if any(identity(r) != key or len(report_numbers(r.report)) != 1 for r in rows):
        return None
    if len({normalized(r.category) for r in rows}) != 1:
        return None
    required = {r.report for r in active or rows}
    candidates = []
    for report in sorted({r.report for r in rows}):
        options = by_report.get(report, ())
        matches = [f for f in options if identity(f) == key]
        if report not in required:
            # A retired registration cannot select the food or contradict it.
            if any(identity(f) != key for f in options):
                return None
        elif not matches:
            return None
        candidates.extend((report, f) for f in matches)
    if not candidates or not all(f.usable for _, f in candidates):
        return None
    if len({f.profile for _, f in candidates}) != 1:
        return None
    return min(((i, f) for i, f in candidates if i in required),
               key=lambda pair: (pair[0], pair[1].code))


def sha256_file(path):
    with path.open("rb") as stream:
        digest = hashlib.sha256()
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
        return digest.hexdigest()


def check_nutrition(basis, unit, kcal, nutrients):
    if basis <= 0 or unit not in ("g", "ml") or not 0 <= kcal <= 9.2 * basis:
        return False
    c, p, f = (nutrients.get(k) for k in ("c", "p", "f"))
    if not all(isinstance(v, (float, int)) and v >= 0 for v in (c, p, f)):
        return False
    # A review filter, not an estimate. Do not rewrite official values.
    return c + p + f <= 1.1 * basis and abs(4 * (c + p) + 9 * f - kcal) <= max(0.4 * basis, 0.3 * kcal)


def repair_index():
    direct, expanded, research = defaultdict(list), defaultdict(list), defaultdict(list)
    with closing(sqlite3.connect(DATABASE.as_uri() + "?mode=ro", uri=True)) as db:
        catalog = {code: (name, maker, basis, unit, kcal, nutrients)
                   for code, name, maker, basis, unit, kcal, nutrients in db.execute(
                       "select code,name,manufacturer,basis,unit,kcal,nutrients from foods")}
    with PROCESSED.open(encoding="utf-8-sig", newline="") as stream:
        reader = csv.reader(stream)
        header = next(reader)
        columns = [header.index(k) for k in ("식품코드", "품목제조보고번호", "제조사명", "수입여부")]
        for row in reader:
            code, report, company_name, imported = (row[i].strip() for i in columns)
            if not report or code not in catalog:
                continue
            name, maker, basis, unit, kcal, nutrients = catalog[code]
            profile = hashlib.sha256(json.dumps([basis, unit, kcal, nutrients]).encode()).digest()
            usable = (imported == "N" and company(maker) == company(company_name)
                      and check_nutrition(basis, unit, kcal, json.loads(nutrients or "{}")))
            food = Food(code, report, name, maker or "", profile, usable)
            direct[report].append(food)
            for number in report_numbers(report):
                expanded[number].append(food)
            if re.fullmatch(r"[0-9]{4}_RD_[0-9]+", report):
                research[identity(food)].append(food)
    return direct, expanded, research


def repair(source):
    out = ROOT / "build/c005-repair"
    baseline = source / "mapping.jsonl"
    pins = {
        baseline: "da532ca498b7c09e1b68a046b1160a6162c2c8ee79ff65dce561b24de8005335",
        PROCESSED: "a586d9a40a714ba8706a2bebfafd597bca8c1dfb1188ccd7fe71d1c4e6e1fdfe",
        DATABASE: "1fe4ba950f9eda7a46bcd5e4d38f10f46858db746d7663140c99dd3f3be0b359",
    }
    for path, digest in pins.items():
        if sha256_file(path) != digest:
            raise ValueError(f"Unexpected baseline: {path}")
    direct, expanded, research = repair_index()
    groups = defaultdict(list)
    for row in read_archive(source, offline=True):
        gtin = gtin14(row["BAR_CD"])
        if gtin:
            groups[gtin].append(Record(row["PRDLST_REPORT_NO"].strip(), row["PRDLST_NM"],
                                       row["BSSH_NM"], row["END_DT"], row["CLSBIZ_DT"],
                                       row["PRDLST_DCNM"]))
    reasons, accepted, review = Counter(), Counter(), Counter()
    additions, evidence, historical, unconfirmed = [], [], [], []
    with baseline.open(encoding="utf-8") as stream:
        for line in stream:
            before = json.loads(line)
            gtin, status = before["gtin14"], before["status"]
            rows = groups.pop(gtin)
            if status == "found":
                continue
            reason = original_reason(rows, direct)
            reasons[reason] += 1
            match = reconcile(rows, expanded)
            live = sorted({r.report for r in rows if r.active})
            if not match:
                # Research identifiers are not manufacturing report numbers.
                options = research.get(identity(rows[0]), ())
                if (reason == "missing_report_link" and len(options) == 1 and options[0].usable
                        and not expanded.get(live[0]) and all(identity(r) == identity(options[0]) for r in rows)):
                    unconfirmed.append(dict(gtin14=gtin, report_no=live[0], research_id=options[0].report,
                                            candidate=options[0].code, name=options[0].name, maker=options[0].maker))
                continue
            report, food = match
            detail = dict(gtin14=gtin, previous=status, reason=reason, report_no=report,
                          candidate=food.code, name=food.name, maker=food.maker,
                          food_reports=food.report, active=live, records=[vars(r) for r in rows])
            if not live:
                review["closed" if any(r.closed for r in rows) else "ended"] += 1
                historical.append(detail)
                continue
            accepted[reason] += 1
            additions.append(dict(gtin14=gtin, status="found", report_no=report, food_code=food.code))
            evidence.append(detail)
    if groups or sum(reasons.values()) != 208863:
        raise ValueError("C005 baseline disagrees with the archive")
    out.mkdir(exist_ok=True, parents=True)
    for name, data in (("additions", additions), ("evidence", evidence),
                       ("historical-review", historical), ("research-review", unconfirmed)):
        with (out / f"{name}.jsonl").open("w", encoding="utf-8", newline="\n") as stream:
            for obj in data:
                stream.write(json.dumps(obj, ensure_ascii=False, separators=(",", ":")) + "\n")
    summary = dict(reasons=reasons, accepted=accepted, total=len(additions),
                   foods=len({r["food_code"] for r in additions}), historical=review,
                   research=len(unconfirmed), sha256=sha256_file(out / "additions.jsonl"))
    (out / "summary.json").write_text(json.dumps(summary, indent=2, sort_keys=True), encoding="utf-8")
    print(json.dumps(summary, sort_keys=True))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--folder", type=Path, default=ROOT / "build/c005-work")
    parser.add_argument("--repair", action="store_true", help="Audit existing local files only; write separate deltas.")
    args = parser.parse_args()
    folder = args.folder
    if args.repair:
        return repair(folder)
    folder.mkdir(exist_ok=True, parents=True)
    foods = defaultdict(list)
    with closing(snapshot()) as db:
        catalog = dict(db.execute("select code,name from foods"))
    with PROCESSED.open(encoding="utf-8-sig", newline="") as stream:
        for row in csv.DictReader(stream):
            report = row["품목제조보고번호"].strip()
            code = row["식품코드"]
            if report and code in catalog:
                foods[report].append((code, normalized(catalog[code])))
    groups = defaultdict(set)
    totals = Counter()
    for row in read_archive(folder):
        totals["records"] += 1
        gtin = gtin14(row["BAR_CD"])
        if not gtin:
            totals["invalid_gtin"] += 1
            continue
        report = (row["PRDLST_REPORT_NO"] or "").strip()
        active = not (row["END_DT"] or row["CLSBIZ_DT"])
        groups[gtin].add((report, normalized(row["PRDLST_NM"]), active))
    with (folder / "mapping.jsonl").open("w", encoding="utf-8", newline="\n") as out:
        for gtin, records in sorted(groups.items()):
            status, report, code = resolve(records, foods)
            totals[status] += 1
            out.write(json.dumps(dict(gtin14=gtin, status=status, report_no=report,
                                      food_code=code), separators=(",", ":")) + "\n")
    print(json.dumps(dict(totals, gtins=len(groups)), sort_keys=True))


if __name__ == "__main__":
    main()
