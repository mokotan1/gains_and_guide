import unittest
from dataclasses import replace

from build_c005 import Food, Record
from build_barcode_reviews import reviewed_alias, distinct_choices


class ReviewTests(unittest.TestCase):
    row = Record("2001044505580", "오뚜기밥", "(주)오뚜기", "", "", "즉석조리식품")
    food = Food("code", row.report, "맛있는 오뚜기밥", "주식회사 오뚜기", b"one", True)

    def test_allowlist(self):
        self.assertTrue(reviewed_alias([self.row], [self.food]))
        for name in ("오뚜기밥 제로", "현미 오뚜기밥", "맛있는 오뚜기밥 300g",
                     "맛있는 오뚜기밥 작은밥", "저당 오뚜기밥", "매운맛 오뚜기밥"):
            self.assertFalse(reviewed_alias([self.row], [replace(self.food, name=name)]))
        for patch in (dict(maker="다른회사"), dict(report="2001044505581"), dict(usable=False)):
            self.assertFalse(reviewed_alias([self.row], [replace(self.food, **patch)]))
        self.assertFalse(reviewed_alias([self.row], [self.food, self.food]))
        self.assertFalse(reviewed_alias([replace(self.row, end="20220101")], [self.food]))
        self.assertFalse(reviewed_alias([replace(self.row, closed="20220101")], [self.food]))

    def test_multi(self):
        first = replace(self.food, name=self.row.name)
        second = replace(first, code="other", name="오뚜기밥 현미")
        row2 = replace(self.row, name=second.name)
        options = {self.row.report:[first,second]}
        self.assertEqual(distinct_choices([self.row,row2], options), [first,second])
        self.assertEqual(distinct_choices([self.row,replace(row2, end="20210101")], options), [])
        options[self.row.report].append(replace(first, profile=b"two"))
        self.assertEqual(distinct_choices([self.row,row2], options), [])
