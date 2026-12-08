"""Bundle public MFDS nutrition and the reviewed food classification in SQLite.

Usage: python scripts/build_mfds_food_catalog.py SOURCE_DIRECTORY
SOURCE_DIRECTORY contains the original combined CSV, both raw-ingredient CSVs,
and the food-category-serving.csv generated for the classification sheet.
"""

import argparse
import csv
import gzip
import json
import re
import shutil
import sqlite3
import tempfile
import unicodedata
from decimal import Decimal, InvalidOperation
from pathlib import Path


GROUPS = {"자연식품": 1, "배달 음식": 2, "완제품": 4}
STORES = {"CU": 1, "GS25": 2, "세븐일레븐": 4, "이마트24": 8}
SEPARATORS = re.compile(r"[\s_\u200b-\u200d\ufeff]+")
AMOUNT = re.compile(r"(\d+(?:\.\d+)?)(g|ml)")
DESTINATION = Path(__file__).resolve().parents[1] / "assets/data/mfds_foods.sqlite.gz"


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


def bits(value, labels):
    return sum(labels.get(label, 0) for label in set(value.split(", ")))


def catalog_rows(directory):
    classified = {
        row["식품코드"]: (
            bits(row["식품군"], GROUPS), bits(row["편의점"], STORES),
            row["1인분·1회량"], row["1회 열량(kcal)"], row["1인분 근거"],
        )
        for row in csv_rows(directory / "food-category-serving.csv")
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
            yield (
                code, name, search_key(name), alias, groups, stores,
                float(basis), unit, float(kcal),
                float(serving) if serving is not None else None, evidence,
                row.get("제조사명", "").strip() or None,
                next((row[key].strip() for key in ("데이터기준일자", "수집일자") if row.get(key, "").strip()), None),
            )
    if seen != classified.keys():
        raise ValueError("The classification and nutrient datasets have different food codes.")


def build(directory, destination):
    with tempfile.TemporaryDirectory() as temporary:
        database_path = Path(temporary) / "foods.sqlite"
        with sqlite3.connect(database_path) as database:
            database.executescript("""
                PRAGMA user_version = 1;
                CREATE TABLE foods (
                    code TEXT PRIMARY KEY, name TEXT NOT NULL,
                    search_name TEXT NOT NULL, search_alias TEXT,
                    groups INTEGER NOT NULL, stores INTEGER NOT NULL,
                    basis REAL NOT NULL, unit TEXT NOT NULL, kcal REAL NOT NULL,
                    portion REAL, evidence TEXT,
                    manufacturer TEXT, source_date TEXT
                );
            """)
            database.executemany("INSERT INTO foods VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                                 catalog_rows(directory))
            statistics = database.execute("""
                SELECT count(*), count(portion), sum(stores != 0)
                FROM foods
            """).fetchone()
            if not all(statistics[:2]) or database.execute("PRAGMA integrity_check").fetchone() != ("ok",):
                raise ValueError("The generated MFDS catalogue is empty or invalid.")
        database.close()
        with database_path.open("rb") as source, destination.open("wb") as target:
            with gzip.GzipFile(filename="", fileobj=target, mode="wb", mtime=0) as archive:
                shutil.copyfileobj(source, archive)
    print(json.dumps(dict(zip(("records", "portions", "stores"), statistics))))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source_directory", type=Path)
    parser.add_argument("--output", type=Path, default=DESTINATION)
    arguments = parser.parse_args()
    build(arguments.source_directory, arguments.output)
