import unittest
from enrich_barcodes import details, select_reference, profile, lines, BASE


class Hints(unittest.TestCase):
    def test_profiles(self):
        for field in ('', '-', None, 'NaN', 'inf', '-1'):
            self.assertIsNone(profile('100g', '8', field, '0', '2'))
        self.assertIsNone(profile('1회', '8', '0', '0', '2'))
        self.assertIsNone(profile('100g', '400', '0', '0', '2'))
        self.assertEqual(profile('250 mL', '0', '0', '0', '0')['basis'], 250)

    def test_identity(self):
        row = dict(END_DT='', CLSBIZ_DT='', PRDLST_NM='알파', BSSH_NM='가나', PRDLST_DCNM='음료')
        self.assertIsNone(details([row, dict(row, PRDLST_NM='베타')]))
        self.assertEqual(details([row, dict(row, BSSH_NM='다라')])['manufacturer'], '')
        old = dict(row, END_DT='20200101')
        self.assertTrue(details([old])['retired'])
        self.assertFalse(details([old, row])['retired'])

    def test_conflict(self):
        report = '195505090011'
        row = ['sample', '알파', '가나', '음료', '', '100g', '8', '0', '0', '2']
        self.assertIsNone(select_reference([row], report, False))
        self.assertIsNone(select_reference([row,row], report, True))
        self.assertEqual(select_reference([row], report, True)[0]['match'], 'name')
        row[4] = '195505090012'
        self.assertIsNone(select_reference([row], report, True))
        row[4] = report
        self.assertEqual(select_reference([row], report, False)[0]['match'], 'report')

    @unittest.skipUnless((BASE/'details.jsonl').exists(), 'Local snapshot required')
    def test_release(self):
        counts = dict(report=0, name=0, identity=0)
        prev = ''
        for row in lines(BASE/'details.jsonl'):
            self.assertLess(prev, row['gtin14'])
            prev = row['gtin14']
            self.assertTrue(row['name'].strip())
            ref = row['nutrition']
            counts[ref['match'] if ref else 'identity'] += 1
            if ref:
                self.assertTrue(row['manufacturer'])
                n = ref['nutrients']
                self.assertIsNotNone(profile(str(ref['basis']) + ref['unit'],ref['kcal'],n['p'],n['f'],n['c']))
        self.assertEqual(counts, dict(report=5316, name=2587, identity=184384))
