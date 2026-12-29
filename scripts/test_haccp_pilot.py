import json
import unittest
from unittest.mock import Mock
from haccp_pilot import EXAMPLE, EXAMPLE_GTIN, assess, extract, lookup, parse_page

LABEL = '100 g당 105 kcal 탄수화물 20 g 단백질 4 g 지방 1 g 포화 지방 0.3 g'
TARGET = dict(gtin14='08800000000008', ean13='8800000000008', report_no='123456789012',
              name='가상 제품', manufacturer='(주)예시식품', category='기타', retired=False)
ROW = dict(barcode=TARGET['ean13'], prdlstReportNo=TARGET['report_no'],
           prdlstNm='가상제품', manufacture='주식회사 예시식품', nutrient=LABEL)


def response(page, count, items):
    return json.dumps(dict(header={'resultCode':'OK'}, body=dict(
        pageNo=page, totalCount=count, items=items)))


class HaccpTest(unittest.TestCase):
    def test_public_sample_not_a_nutrition_source(self):
        page, total, rows = parse_page(EXAMPLE)
        self.assertEqual((page, total), (1,1))
        self.assertEqual(rows[0]['barcode'].zfill(14), EXAMPLE_GTIN)
        self.assertIsNone(extract(rows[0]['nutrient']))

    def test_variants(self):
        for items in [[ROW], {'item':ROW}, [{'item':ROW}], {'item':[ROW]}]:
            self.assertEqual(parse_page(response(1,1,items))[2], [ROW])
        self.assertEqual(parse_page(response(1,0,[]))[2], [])
        with self.assertRaises(ValueError):
            parse_page(response(1,1,[]))
        with self.assertRaises(ValueError):
            parse_page(response(1,0,[]).replace('OK','FAIL'))

    def test_quantity_and_zeros(self):
        self.assertEqual(extract(LABEL), (100,'g',105,20,4,1))
        self.assertEqual(extract('250ml당 0kcal 탄수화물0g 단백질0g 지방0g'),
                         (250,'ml',0,0,0,0))
        for bad in (LABEL.replace('100 g당','총 내용량 210g'), LABEL*2,
                    LABEL.replace('지방 1 g',''), LABEL.replace('20 g','20 g 미만'),
                    LABEL.replace('105 kcal','800 kcal'), LABEL.replace('4 g','-4 g')):
            self.assertIsNone(extract(bad))

    def test_outcomes(self):
        for rows, status in (
            (None,'미조회'), ([], '보고번호 내 미일치'), ([ROW], '신규 영양값 후보'),
            ([dict(ROW,barcode='')], '결측'), ([dict(ROW,nutrient='')], '결측'),
            ([dict(ROW,manufacture='다른회사')], '오매칭 검토'),
            ([dict(ROW,prdlstNm='가상제품 제로')], '오매칭 검토'),
            ([ROW,dict(ROW,nutrient=LABEL.replace('105','104'))], '오매칭 검토')):
            self.assertEqual(assess(TARGET,rows)['status'], status)
        self.assertEqual(assess(dict(TARGET,retired=True),[ROW])['status'], '종료 이력 보류')

    def test_pagination_and_repeated_page(self):
        session = Mock()
        first = Mock(status_code=200, content=response(1,2,[ROW]))
        last = Mock(status_code=200, content=response(2,2,[ROW]))
        session.get.side_effect = [first,last,first,first]
        self.assertEqual(lookup(session,'stub',TARGET['report_no']), [ROW,ROW])
        with self.assertRaises(ValueError):
            lookup(session,'stub',TARGET['report_no'])
        self.assertFalse(session.get.call_args.kwargs['allow_redirects'])
