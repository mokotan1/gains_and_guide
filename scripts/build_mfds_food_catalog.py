"""Bundle public MFDS nutrition and the reviewed food classification in SQLite.

Usage: python scripts/build_mfds_food_catalog.py SOURCE_DIRECTORY
SOURCE_DIRECTORY contains the combined CSV, the detailed processed, dish and
raw CSVs, and the food-category-serving.csv generated for the classification.
"""

import argparse
import base64
import csv
import gzip
import json
import random
import re
import shutil
import sqlite3
import tempfile
import textwrap
import unicodedata
from collections import defaultdict
from decimal import Decimal, InvalidOperation
from pathlib import Path
from statistics import median


GROUPS = {"자연식품": 1, "배달 음식": 2, "완제품": 4}
STORES = {"CU": 1, "GS25": 2, "세븐일레븐": 4, "이마트24": 8}
SEPARATORS = re.compile(r"[\s_\u200b-\u200d\ufeff]+")
AMOUNT = re.compile(r"(\d+(?:\.\d+)?)(g|ml)")
ROOT = Path(__file__).resolve().parents[1]
DESTINATION = ROOT / "assets/data/mfds_foods.sqlite.gz"
REPORT = ROOT / "outputs/nutrient-imputation-report"
SERVER_BANDS = ROOT / "supabase/functions/foods/category_bands.ts"
HOLDOUT_SEED = 20261209
HOLDOUT_FRACTION = 0.30
RANGE_CODES = ("kcal", "p", "f", "c")
LEVEL_PREFIX = {"rep": "대표식품:", "sub": "소분류:"}
NUTRIENT_COLUMNS = {
    "수분(g)": "w",
    "단백질(g)": "p",
    "지방(g)": "f",
    "회분(g)": "as",
    "탄수화물(g)": "c",
    "당류(g)": "su",
    "식이섬유(g)": "fi",
    "칼슘(mg)": "ca",
    "철(mg)": "fe",
    "인(mg)": "ph",
    "칼륨(mg)": "k",
    "나트륨(mg)": "na",
    "비타민 A(μg RAE)": "va",
    "레티놀(μg)": "re",
    "베타카로틴(μg)": "bc",
    "티아민(mg)": "b1",
    "리보플라빈(mg)": "b2",
    "니아신(mg)": "b3",
    "비타민 C(mg)": "vc",
    "비타민 D(μg)": "vd",
    "콜레스테롤(mg)": "ch",
    "포화지방산(g)": "sf",
    "트랜스지방산(g)": "tf",
}


def csv_rows(path):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        yield from csv.DictReader(stream)


def search_key(text):
    return SEPARATORS.sub("", unicodedata.normalize("NFC", text).lower())


def positive_amount(text):
    match = AMOUNT.fullmatch(search_key(text))
    if match and Decimal(match[1]) > 0:
        return Decimal(match[1]), match[2]
    return None, None


def energy(text):
    try:
        value = Decimal(text.replace(",", "").strip())
    except InvalidOperation:
        return None
    return value if value.is_finite() and 0 <= value <= 2147483647 else None


def measured_nutrients(row):
    nutrients = {}
    for column, code in NUTRIENT_COLUMNS.items():
        raw = row[column].strip()
        if not raw:
            continue
        try:
            value = float(raw.replace(",", ""))
        except ValueError:
            continue
        if 0 <= value < float("inf"):
            nutrients[code] = int(value) if value.is_integer() else value
    return nutrients


def compact_json(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"))


def short(value):
    rounded = float(f"{value:.3g}")
    return int(rounded) if rounded.is_integer() else rounded


def category(row, column):
    value = row[column].strip()
    return value if value and value != "해당없음" else None


def collect_observations(directory):
    """Keep one observation per catalog code at a common 100 g/ml basis."""
    files = [directory / "processed-source-1.csv", directory / "food-source-1.csv",
             *sorted(directory.glob("raw-source-*.csv"))]
    by_code = {}
    cohorts = defaultdict(lambda: defaultdict(list))
    counts = defaultdict(int)
    for path in files:
        for row in csv_rows(path):
            code = row["식품코드"]
            if not code or code in by_code:
                continue
            basis, unit = positive_amount(row["영양성분함량기준량"])
            kcal = energy(row["에너지(kcal)"])
            if basis is None or kcal is None:
                raise ValueError(f"{code} has no usable nutrient basis or energy in {path.name}.")
            key = (row["데이터구분코드"].strip(), category(row, "대표식품명"),
                   category(row, "식품소분류명"), unit)
            by_code[code] = key
            counts[key] += 1
            values = measured_nutrients(row)
            values["kcal"] = float(kcal)
            factor = 100 / float(basis)
            cohort = cohorts[key]
            for nutrient, value in values.items():
                cohort[nutrient].append(value * factor)
    return by_code, cohorts, counts


def percentiles(values):
    values.sort()
    n = len(values)

    def percentile(p):
        index = (n - 1) * p
        lo = int(index)
        hi = min(lo + 1, n - 1)
        return values[lo] + (values[hi] - values[lo]) * (index - lo)

    return (n, *(percentile(p) for p in (0.10, 0.25, 0.50, 0.75, 0.90)))


def add_donors(buckets, key, values):
    data_type, rep, sub, unit = key
    for level, name in (("rep", rep), ("sub", sub)):
        if name is not None:
            buckets[data_type, level, name, unit].extend(values)
            buckets[data_type, level, name, None].extend(values)


def estimate_band(bands, key, nutrient):
    data_type, rep, sub, unit = key
    # Exhaust same-unit choices before pooling g and ml.
    for donor_unit in (unit, None):
        for level, name, minimum in (("rep", rep, 10), ("sub", sub, 10), ("rep", rep, 5)):
            band = bands.get((data_type, level, name, donor_unit), {}).get(nutrient)
            if band is not None and band[0] >= minimum:
                n, p10, _, p50, _, p90 = band
                confidence = "m" if donor_unit == unit and level == "rep" and n >= 10 else "l"
                return short(p50), short(p10), short(p90), n, LEVEL_PREFIX[level] + name, confidence
    return None


def relative_ranges(bands):
    ranges = {}
    for code in RANGE_CODES:
        band = bands.get(code)
        if band is None:
            continue
        n, _, p25, p50, p75, _ = band
        if n >= 20 and p50 > 0:
            ranges[code] = [short(max(0.5, min(1, p25 / p50))),
                            short(max(1, min(2, p75 / p50)))]
    return ranges


def category_ranges(bands, key):
    data_type, rep, sub, unit = key
    for donor_unit in (unit, None):
        for level, name in (("rep", rep), ("sub", sub)):
            ranges = relative_ranges(bands.get((data_type, level, name, donor_unit), {}))
            if "kcal" in ranges:
                return ranges, LEVEL_PREFIX[level] + name
    return {}, None


def coverage(measured, estimated, total):
    missing = total - measured
    return {
        "foods": total, "measured": measured, "missing_before": missing,
        "estimated": estimated, "missing_after": missing - estimated,
        "coverage_before": measured / total,
        "coverage_after": (measured + estimated) / total,
        "share_of_missing_filled": estimated / missing if missing else None,
    }


def holdout_metrics(samples, hidden_count):
    errors = [abs(prediction - actual) / actual
              for actual, prediction, _, _ in samples if actual > 0]
    matching_zeros = sum(actual == prediction == 0 for actual, prediction, _, _ in samples)
    n = len(samples)
    return {
        "hidden": hidden_count, "predicted": n,
        "prediction_coverage": n / hidden_count if hidden_count else None,
        "relative_error_samples": len(errors),
        "median_relative_error": median(errors) if errors else None,
        "within_25_percent": (sum(e <= 0.25 for e in errors) + matching_zeros) / n if n else None,
        "within_50_percent": (sum(e <= 0.50 for e in errors) + matching_zeros) / n if n else None,
        "p10_p90_containment": sum(lo <= actual <= hi for actual, _, lo, hi in samples) / n if n else None,
    }


def fit_bands(cohorts, counts):
    rng = random.Random(HOLDOUT_SEED)
    bands = defaultdict(dict)
    validation = {}
    report = {}
    strata = defaultdict(list)
    for key in cohorts:
        data_type, rep, sub, unit = key
        # One split per entry/nutrient, shared by both category levels and unit
        # pools, so a hidden measurement cannot leak through a fallback group.
        strata[data_type, "rep" if rep else "sub", rep or sub, unit].append(key)

    for code in ("kcal", *NUTRIENT_COLUMNS.values()):
        full, training = defaultdict(list), defaultdict(list)
        hidden = []
        for keys in strata.values():
            for key in keys:
                values = cohorts[key].get(code)
                if values:
                    add_donors(full, key, values)
            if code == "kcal":
                continue
            observations = [(key, value) for key in keys for value in cohorts[key].get(code, ())]
            held_indices = set(rng.sample(range(len(observations)),
                                         round(HOLDOUT_FRACTION * len(observations))))
            for i, (key, value) in enumerate(observations):
                if i in held_indices:
                    hidden.append((key, value))
                else:
                    add_donors(training, key, (value,))
        for key, values in full.items():
            bands[key][code] = percentiles(values)
        if code == "kcal":
            continue
        training_bands = {key: {code: percentiles(values)} for key, values in training.items()}
        predictions = []
        for key, actual in hidden:
            estimate = estimate_band(training_bands, key, code)
            if estimate is not None:
                predictions.append((actual, *estimate[:3]))
        validation[code] = holdout_metrics(predictions, len(hidden))

    for code in NUTRIENT_COLUMNS.values():
        by_type = defaultdict(lambda: [0, 0, 0])
        for key, total in counts.items():
            measured = len(cohorts[key].get(code, ()))
            estimated = total - measured if measured < total and estimate_band(bands, key, code) else 0
            by_type[key[0]][0] += measured
            by_type[key[0]][1] += estimated
            by_type[key[0]][2] += total
        report[code] = {
            **coverage(*(sum(values) for values in zip(*by_type.values()))),
            "by_data_type": {kind: coverage(*values) for kind, values in sorted(by_type.items())},
            "holdout": validation[code],
        }
    return bands, report


def export_server_bands(bands):
    # Sparse entries, [n, p10, p50, p90], indexed by data type, level, name and
    # unit. An identical pooled band reuses the same-unit variant at runtime.
    exported = {}
    for (data_type, level, name, unit), stats in sorted(
            bands.items(), key=lambda entry: (*entry[0][:3], entry[0][3] or "")):
        minimum = 5 if level == "rep" else 10
        estimates = {
            code: [n, short(p10), short(p50), short(p90)]
            for code, (n, p10, _, p50, _, p90) in stats.items()
            if code != "kcal" and n >= minimum
        }
        ranges = relative_ranges(stats)
        result = {**estimates, **({"_r": ranges} if "kcal" in ranges else {})}
        if result:
            level_bands = exported.setdefault(data_type, {}).setdefault(level, {})
            level_bands.setdefault(name, {})[unit or "*"] = result
    for levels in exported.values():
        for names in levels.values():
            for variants in names.values():
                pooled = variants.get("*")
                for unit in ("g", "ml"):
                    if unit in variants and variants[unit] == pooled:
                        variants[unit] = "*"
    packed = base64.b64encode(gzip.compress(
        compact_json(exported).encode("utf-8"), mtime=0)).decode("ascii")
    lines = "\n".join(f'  "{line}",' for line in textwrap.wrap(packed, 120))
    return (
        "// Generated by scripts/build_mfds_food_catalog.py.\n"
        "// Gzip-packed JSON indexed by MFDS data type, category level, name and unit.\n"
        f"const base64 = [\n{lines}\n].join(\"\");\n"
        "const bytes = Uint8Array.from(atob(base64), (character) => character.charCodeAt(0));\n"
        "const decoded = new Blob([bytes]).stream().pipeThrough(new DecompressionStream(\"gzip\"));\n"
        "export const categoryBands: unknown = await new Response(decoded).json();\n"
    )


def bits(value, labels):
    return sum(labels.get(label, 0) for label in set(value.split(", ")))


def catalog_rows(directory, categories, bands):
    classified = {
        row["식품코드"]: (
            bits(row["식품군"], GROUPS), bits(row["편의점"], STORES),
            row["1인분·1회량"], row["1회 열량(kcal)"], row["1인분 근거"],
        )
        for row in csv_rows(directory / "food-category-serving.csv")
    }
    choices = {
        key: (
            {nutrient: estimate for nutrient in NUTRIENT_COLUMNS.values()
             if (estimate := estimate_band(bands, key, nutrient)) is not None},
            category_ranges(bands, key),
        )
        for key in set(categories.values())
    }
    inputs = [directory / "mfds-2026-11-30-original.csv", *sorted(directory.glob("raw-source-*.csv"))]
    seen = set()
    for path in inputs:
        for row in csv_rows(path):
            code = row["식품코드"]
            if not code or code in seen:
                continue
            seen.add(code)
            groups, stores, portion, portion_kcal, evidence = classified[code]
            name = row["식품명"].strip()
            basis, unit = positive_amount(row["영양성분함량기준량"])
            kcal = energy(row["에너지(kcal)"])
            if basis is None or kcal is None:
                raise ValueError(f"{code} has no usable nutrient basis or energy.")
            serving, serving_unit = positive_amount(portion)
            if not portion_kcal or unit != serving_unit:
                serving, evidence = None, None
            elif kcal * serving / basis > 2147483647:
                serving, evidence = None, None
            alias = None
            if "피자" in name and any(word in name for word in ("간편조리세트", "밀키트")):
                alias = "피자밀키트"
            key = categories[code]
            if key[0] != row["데이터구분코드"].strip() or key[3] != unit:
                raise ValueError(f"{code} has conflicting category type or basis unit.")
            nutrients = measured_nutrients(row)
            factor = float(basis) / 100
            candidates, (ranges, source) = choices[key]
            snapshot = {}
            estimates = {}
            for nutrient, estimate in candidates.items():
                if nutrient not in nutrients:
                    estimates[nutrient] = (
                        estimate if factor == 1 else
                        (*(short(amount * factor) for amount in estimate[:3]), *estimate[3:])
                    )
            if estimates:
                snapshot["_e"] = estimates
            if ranges:
                snapshot["_r"] = ranges
                snapshot["_rs"] = source
            snapshot.update(nutrients)
            yield (
                code, name, search_key(name), alias, groups, stores,
                float(basis), unit, float(kcal),
                float(serving) if serving is not None else None, evidence,
                row.get("제조사명", "").strip() or None,
                next((row[key].strip() for key in ("데이터기준일자", "수집일자") if row.get(key, "").strip()), None),
                compact_json(snapshot) if snapshot else None,
            )
    if seen != classified.keys() or seen != categories.keys():
        raise ValueError("The classification, combined and detailed datasets have different food codes.")


def write_report(path, report):
    path.with_suffix(".json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    def pct(value):
        return "—" if value is None else f"{value:.1%}"

    catalog = report["catalog"]
    before = catalog["gzip_bytes_before"]
    previous_size = "unavailable" if before is None else f"{before / 1_000_000:.2f} MB"
    lines = [
        "# MFDS nutrient imputation",
        "",
        f'{catalog["records"]:,} foods from processed, dish and raw CSVs. '
        f'Catalog gzip {previous_size} → {catalog["gzip_bytes_after"] / 1_000_000:.2f} MB. '
        f'Server bands {catalog["server_bands_bytes"] / 1_000:.2f} KB.',
        "",
        "Each nutrient uses the median of measured siblings in the same data type. "
        "The lookup tries representative n ≥ 10, small category n ≥ 10, then representative "
        "n ≥ 5 within the same basis unit before trying pooled units. Zero is measured. "
        "Estimate bounds are p10–p90. Energy and macro factors use the category IQR "
        "relative to the median, with at least 20 samples.",
        "",
        f"Seed {HOLDOUT_SEED} hides approximately {HOLDOUT_FRACTION:.0%} of measurements "
        "per nutrient and representative category (small category if absent), stratified by "
        "data type and unit. Held values are excluded from every fallback. Relative error "
        "uses positive actuals. The tolerance and containment columns include predicted "
        "zeros, with zero actuals counted within tolerance only when predicted as zero.",
        "",
        "| Nutrient | Missing before | Missing after | Missing filled | Coverage before → after "
        "| Held out | Predicted | Median relative error | ±25% | ±50% | p10–p90 containment |",
        "| --- | ---: | ---: | ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    for name, code in NUTRIENT_COLUMNS.items():
        row = report["nutrients"][code]
        holdout = row["holdout"]
        lines.append(
            f'| {name} | {row["missing_before"]:,} | {row["missing_after"]:,} '
            f'| {pct(row["share_of_missing_filled"])} '
            f'| {pct(row["coverage_before"])} → {pct(row["coverage_after"])} '
            f'| {holdout["hidden"]:,} | {holdout["predicted"]:,} '
            f'| {pct(holdout["median_relative_error"])} '
            f'| {pct(holdout["within_25_percent"])} | {pct(holdout["within_50_percent"])} '
            f'| {pct(holdout["p10_p90_containment"])} |'
        )
    path.with_suffix(".md").write_text("\n".join(lines) + "\n", encoding="utf-8")


def publish_reports(report_path, server_path, server_content, report):
    # Prepare the files in their own directories before replacing any of them.
    with tempfile.TemporaryDirectory(dir=report_path.parent) as reports_stage, \
            tempfile.TemporaryDirectory(dir=server_path.parent) as server_stage:
        staged_report = Path(reports_stage) / report_path.name
        staged_server = Path(server_stage) / server_path.name
        write_report(staged_report, report)
        staged_server.write_text(server_content, encoding="utf-8", newline="\n")
        for suffix in (".json", ".md"):
            staged_report.with_suffix(suffix).replace(report_path.with_suffix(suffix))
        staged_server.replace(server_path)


def build(directory, destination, report_path=REPORT, server_path=SERVER_BANDS):
    old_size = destination.stat().st_size if destination.exists() else None
    categories, cohorts, counts = collect_observations(directory)
    bands, nutrients = fit_bands(cohorts, counts)
    range_counts = dict.fromkeys(RANGE_CODES, 0)
    for key, count in counts.items():
        ranges, _ = category_ranges(bands, key)
        for nutrient in ranges:
            range_counts[nutrient] += count
    server_content = export_server_bands(bands)
    server_size = len(server_content.encode("utf-8"))
    if server_size >= 400_000:
        raise ValueError(f"The server bands use {server_size:,} bytes (limit 400,000).")

    with tempfile.TemporaryDirectory() as temporary:
        database_path = Path(temporary) / "foods.sqlite"
        with sqlite3.connect(database_path) as database:
            database.executescript("""
                PRAGMA user_version = 3;
                CREATE TABLE catalog_foods (
                    code TEXT PRIMARY KEY, name TEXT NOT NULL,
                    search_name TEXT NOT NULL, search_alias TEXT,
                    groups INTEGER NOT NULL, stores INTEGER NOT NULL,
                    basis REAL NOT NULL, unit TEXT NOT NULL, kcal REAL NOT NULL,
                    portion REAL, evidence TEXT,
                    manufacturer TEXT, source_date TEXT, nutrient_id INTEGER
                );
                CREATE TABLE catalog_nutrients (
                    id INTEGER PRIMARY KEY, nutrients TEXT NOT NULL
                );
                CREATE TEMP TABLE staging AS
                    SELECT code, name, search_name, search_alias, groups, stores,
                           basis, unit, kcal, portion, evidence, manufacturer, source_date,
                           CAST(NULL AS TEXT) AS nutrients
                    FROM catalog_foods;
                CREATE TEMP TABLE nutrient_ids (
                    food_rowid INTEGER PRIMARY KEY, id INTEGER NOT NULL
                );
                CREATE VIEW foods AS
                    SELECT f.rowid AS rowid, f.code, f.name, f.search_name, f.search_alias,
                           f.groups, f.stores, f.basis, f.unit, f.kcal, f.portion,
                           f.evidence, f.manufacturer, f.source_date, n.nutrients
                    FROM catalog_foods f LEFT JOIN catalog_nutrients n ON n.id = f.nutrient_id;
            """)
            database.executemany("INSERT INTO staging VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                                 catalog_rows(directory, categories, bands))
            # Nearby rows often share long estimate prefixes. Sort the payloads
            # for gzip locality and leave the food search's original rowids intact.
            previous, nutrient_id = None, 0
            ordered_payloads = database.execute("""
                SELECT rowid, nutrients FROM staging
                WHERE nutrients IS NOT NULL ORDER BY nutrients, rowid
            """)
            for food_rowid, payload in ordered_payloads:
                if previous != payload:
                    nutrient_id += 1
                    database.execute("INSERT INTO catalog_nutrients VALUES (?, ?)",
                                     (nutrient_id, payload))
                    previous = payload
                database.execute("INSERT INTO nutrient_ids VALUES (?, ?)", (food_rowid, nutrient_id))
            database.execute("""
                INSERT INTO catalog_foods
                SELECT s.code, s.name, s.search_name, s.search_alias, s.groups, s.stores,
                       s.basis, s.unit, s.kcal, s.portion, s.evidence, s.manufacturer,
                       s.source_date, n.id
                FROM staging s LEFT JOIN nutrient_ids n ON n.food_rowid = s.rowid
                ORDER BY s.rowid
            """)
            database.execute(
                "CREATE INDEX foods_search_keys ON catalog_foods(search_name, search_alias, groups, stores)"
            )
            statistics = database.execute("""
                SELECT count(*), count(portion), sum(stores != 0)
                FROM catalog_foods
            """).fetchone()
            if not all(statistics[:2]) or database.execute("PRAGMA integrity_check").fetchone() != ("ok",):
                raise ValueError("The generated MFDS catalogue is empty or invalid.")
        database.close()
        sqlite_size = database_path.stat().st_size
        with tempfile.NamedTemporaryFile(dir=destination.parent, delete=False) as target:
            compressed_path = Path(target.name)
        try:
            with database_path.open("rb") as source, compressed_path.open("wb") as target:
                with gzip.GzipFile(filename="", fileobj=target, mode="wb", mtime=0) as archive:
                    shutil.copyfileobj(source, archive)
            new_size = compressed_path.stat().st_size
            if new_size >= 40_000_000:
                raise ValueError(f"The compressed catalog uses {new_size:,} bytes (limit 40,000,000).")
            catalog = {
                **dict(zip(("records", "portions", "stores"), statistics)),
                "gzip_bytes_before": old_size, "gzip_bytes_after": new_size,
                "sqlite_bytes": sqlite_size, "server_bands_bytes": server_size,
                "foods_with_ranges": range_counts,
            }
            publish_reports(report_path, server_path, server_content, {
                "catalog": catalog, "holdout_seed": HOLDOUT_SEED,
                "holdout_fraction": HOLDOUT_FRACTION, "nutrients": nutrients,
            })
            compressed_path.replace(destination)
        finally:
            compressed_path.unlink(missing_ok=True)
    print(json.dumps(catalog, indent=2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source_directory", type=Path)
    parser.add_argument("--output", type=Path, default=DESTINATION)
    parser.add_argument("--report", type=Path, default=REPORT, help="Path without an extension.")
    parser.add_argument("--server-bands", type=Path, default=SERVER_BANDS)
    arguments = parser.parse_args()
    build(arguments.source_directory, arguments.output, arguments.report, arguments.server_bands)
