import json
import sqlite3
import unittest
from contextlib import closing
from dataclasses import replace

from build_c005 import (DATABASE, ROOT, Food, Record, check_nutrition, gtin14, normalized,
                        product_name, reconcile, report_numbers, resolve, sha256_file)


class MappingTest(unittest.TestCase):
    def setUp(self):
        self.foods = {"123": [("F1", normalized("테스트 Ａ"))]}
        self.active = ("123", normalized("테스트a"), True)

    def test_gtin(self):
        self.assertEqual(gtin14("8801007001647"), gtin14("08801007001647"))
        for value in ("8801007001648", "0" * 14, "123", None):
            self.assertIsNone(gtin14(value))

    def test_exact(self):
        self.assertEqual(resolve({self.active}, self.foods), ("found", "123", "F1"))

    def test_incomplete(self):
        self.assertEqual(resolve({self.active}, {})[0], "incomplete")
        self.assertEqual(resolve({("123", "테스트a", False)}, self.foods)[0], "incomplete")

    def test_reused_number(self):
        records = {self.active, ("456", "예전제품", False)}
        self.assertEqual(resolve(records, self.foods), ("ambiguous", None, None))

    def test_name_or_food_conflict(self):
        other = ("123", "다른제품", True)
        for records in ({other}, {self.active, other}):
            self.assertEqual(resolve(records, self.foods), ("ambiguous", "123", None))
        self.foods["123"].append(("F2", "테스트a"))
        self.assertEqual(resolve({self.active}, self.foods), ("ambiguous", "123", None))


class RepairTest(unittest.TestCase):
    def setUp(self):
        self.row = Record("19920624042688", "디아망", "(주)상일", "", "", "탄산수")
        self.second = replace(self.row, report="19920624042610")
        self.food = Food("F1", "19920624042688/19920624042610", "디아망", "상일㈜", b"same", True)
        self.index = {i: [self.food] for i in report_numbers(self.food.report)}

    def test_composite_uses_whole_numbers(self):
        self.assertEqual(reconcile([self.row], self.index), (self.row.report, self.food))
        self.assertIsNone(reconcile([replace(self.row, report="1992062404268")], self.index))
        for raw in ("19920624042688/unknown", "2024_RD_10474", "19920624042688-19920624042610"):
            self.assertFalse(report_numbers(raw))

    def test_every_active_registration_must_match(self):
        rows = [self.row, self.second]
        self.assertEqual(reconcile(rows, self.index), reconcile(rows[::-1], self.index))
        self.assertIsNone(reconcile(rows, {self.row.report: [self.food]}))
        self.index[self.second.report] = [replace(self.food, code="F2", profile=b"different")]
        self.assertIsNone(reconcile(rows, self.index))
        self.assertIsNone(reconcile([self.row, replace(self.second, end="20240601")], self.index))

    def test_inactive_cannot_choose_or_override_current(self):
        old = replace(self.second, closed="20240601")
        self.assertEqual(reconcile([old, self.row], self.index), (self.row.report, self.food))
        self.assertIsNone(reconcile([replace(old, name="디아망 라임"), self.row], self.index))

    def test_identity_guards(self):
        for row in (replace(self.row, maker="상일제2공장"), replace(self.row, name="디아망제로"),
                    replace(self.row, maker="상일푸드")):
            self.assertIsNone(reconcile([row], self.index))
        self.assertIsNone(reconcile([self.row, replace(self.second, category="혼합음료")], self.index))
        self.assertIsNone(reconcile([self.row], {self.row.report: [replace(self.food, usable=False)]}))

    def test_punctuation_preserves_flavours_and_numbers(self):
        self.assertEqual(product_name("코카·콜라 제로"), product_name("코카콜라제로"))
        for a, b in (("8곡연양갱", "7곡연양갱"), ("1.5L", "15L"), ("0%", "0"),
                     ("1-2", "12"), ("A+", "A"), ("두유(저당)", "두유"), ("1,5", "15")):
            self.assertNotEqual(product_name(a), product_name(b))

    def test_exact_name_distinguishes_duplicate_reports(self):
        self.index[self.row.report].append(replace(self.food, name="디아망 자몽", code="F2"))
        self.assertEqual(reconcile([self.row], self.index), (self.row.report, self.food))
        self.index[self.row.report].append(replace(self.food, code="F3", profile=b"different"))
        self.assertIsNone(reconcile([self.row], self.index))

    def test_macro_sanity_does_not_fill_missing_values(self):
        self.assertTrue(check_nutrition(100, "ml", 0, dict(c=0, p=0, f=0)))
        self.assertTrue(check_nutrition(100, "g", 230, dict(c=3, p=14, f=18)))
        self.assertFalse(check_nutrition(100, "g", 118, dict(c=4.6, p=4, f=2.6)))
        self.assertFalse(check_nutrition(100, "g", 239, dict(c=97.83, p=0, f=0)))
        self.assertFalse(check_nutrition(100, "g", 0, dict(c=0, p=0)))


OUTPUT = ROOT / "build/c005-repair"


@unittest.skipUnless((OUTPUT / "summary.json").exists(), "Run build_c005.py --repair first")
class SnapshotRepairTest(unittest.TestCase):
    def test_full_delta_against_original_catalog(self):
        baseline = ROOT / "build/c005-work/mapping.jsonl"
        self.assertEqual(sha256_file(baseline),
                         "da532ca498b7c09e1b68a046b1160a6162c2c8ee79ff65dce561b24de8005335")
        self.assertEqual(sha256_file(OUTPUT / "additions.jsonl"),
                         "cc1a6a34292a1d4ad5d20fc06d239248f41598e0ceec8c6a6bf86909bb939468")
        with baseline.open(encoding="utf-8") as stream:
            states = {r["gtin14"]: r["status"] for r in map(json.loads, stream)}

        def read(name):
            with (OUTPUT / (name + ".jsonl")).open(encoding="utf-8") as stream:
                return list(map(json.loads, stream))

        added, evidence = read("additions"), read("evidence")
        self.assertEqual(len(added), len(evidence))
        keys = {r["gtin14"] for r in added}
        self.assertEqual(len(added), 820)
        self.assertEqual(len(keys), 820)
        self.assertEqual(sum(states[g] == "incomplete" for g in keys), 205)
        for name in ("historical-review", "research-review"):
            self.assertTrue(keys.isdisjoint(r["gtin14"] for r in read(name)))
        with closing(sqlite3.connect(DATABASE.as_uri() + "?mode=ro", uri=True)) as db:
            for row, proof in zip(added, evidence):
                g = row["gtin14"]
                self.assertEqual(gtin14(g), g)
                self.assertEqual(g, proof["gtin14"])
                self.assertEqual(states[g], proof["previous"])
                self.assertIn(states[g], ("incomplete", "ambiguous"))
                self.assertEqual(row["status"], "found")
                self.assertEqual(row["food_code"], proof["candidate"])
                self.assertIn(row["report_no"], proof["food_reports"].split("/"))
                self.assertIn(row["report_no"], {r["report"] for r in proof["records"]
                                                 if not (r["end"] or r["closed"])})
                actual = db.execute("select name,manufacturer from foods where code=?",
                                    (row["food_code"],)).fetchone()
                self.assertEqual(actual, (proof["name"], proof["maker"]))


if __name__ == "__main__":
    unittest.main()
