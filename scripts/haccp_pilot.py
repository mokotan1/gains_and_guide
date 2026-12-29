"""Local, read-only comparison of public C005 rows with HACCP API 15033307.

Default mode uses a historical public example only. The live option requires
the approved HACCP service key in the process environment. No raw responses,
URLs with keys, scan events or customer information are recorded.
"""
import argparse
from collections import Counter
import csv
import json
import os
from pathlib import Path
import re
import time
import unicodedata
from urllib.parse import unquote
import xml.etree.ElementTree as ET

from build_c005 import ROOT, company, gtin14, normalized, check_nutrition

BASE = ROOT / 'build/barcode-enrich'
OUT = ROOT / 'outputs/haccp-pilot'
URL = 'https://apis.data.go.kr/B553748/CertImgListServiceV3/getCertImgListServiceV3'
EXAMPLE_GTIN = '08809549135325'
# Selected fields from the public historical HACCP guide, pages 7–8.
# This is deliberately outside the pilot, not a live response.
EXAMPLE = """<response><header><resultCode>OK</resultCode></header><body>
<pageNo>1</pageNo><numOfRows>10</numOfRows><totalCount>1</totalCount>
<items><item><prdlstReportNo>201704760012</prdlstReportNo>
<prdlstNm>미소담은 돈까스</prdlstNm><nutrient>알수없음</nutrient>
<barcode>8809549135325</barcode><capacity>480g</capacity>
<manufacture>㈜그린팜푸드 농업회사법인 전주완주군봉동읍은하율소로 179-47</manufacture>
</item></items></body></response>"""
FIELDS = ('gtin14','ean13','name','manufacturer','category','retired','report_no',
          'status','reason','basis','unit','kcal','carbs_g','protein_g','fat_g')


def jsonlines(path):
    with path.open(encoding='utf8') as f:
        for line in f:
            yield json.loads(line)


def read_pilot():
    with (BASE/'pilot-300.csv').open(encoding='utf-8-sig', newline='') as f:
        codes = [row['ean13'] for row in csv.DictReader(f)]
    labels = {r['gtin14']:r for r in jsonlines(BASE/'pilot-key.jsonl')}
    if (len(codes) != 300 or len(set(codes)) != 300 or
            any(len(code) != 13 or not gtin14(code) for code in codes) or
            set(labels) != {gtin14(code) for code in codes} or EXAMPLE_GTIN in labels):
        raise ValueError('Pilot does not match its answer key')
    labels[EXAMPLE_GTIN] = next(r for r in jsonlines(BASE/'details.jsonl')
                                if r['gtin14'] == EXAMPLE_GTIN)
    reports = {r['gtin14']:r['report_no'] for r in jsonlines(ROOT/'build/c005-work/mapping.jsonl')
               if r['gtin14'] in labels and r['status']=='incomplete'}
    for code, row in labels.items():
        if row['nutrition'] is not None or not re.fullmatch(r'[0-9]{10,20}', reports.get(code) or ''):
            raise ValueError('Unexpected pilot input')
        row.update(ean13=code[1:], report_no=reports[code])
    return labels.pop(EXAMPLE_GTIN), list(labels.values())


def parse_page(raw):
    """Accept the Swagger JSON envelope, wrapped items, and XML. Fail closed."""
    if isinstance(raw, bytes):
        raw = raw.decode('utf-8-sig')
    if raw.lstrip().startswith('<'):
        if '<!DOCTYPE' in raw.upper():
            raise ValueError('Unsupported XML')
        root = ET.fromstring(raw)
        status = root.findtext('header/resultCode')
        data = root.find('body')
        if data is None:
            raise ValueError('No response body')
        total = int(data.findtext('totalCount', '-1'))
        page = int(data.findtext('pageNo', '1'))
        rows = [{v.tag:v.text or '' for v in x} for x in data.findall('items/item')]
    else:
        doc = json.loads(raw)
        doc = doc.get('response', doc)
        status = doc['header']['resultCode']
        data = doc['body']
        total = int(data['totalCount'])
        page = int(data.get('pageNo', 1))
        items = data.get('items') or []
        if isinstance(items, dict):
            items = items.get('item', items)
        if isinstance(items, dict):
            items = [items]
        rows = [item.get('item', item) for item in items]
    if (str(status).upper() not in ('OK','00','0','0000','SUCCESS') or total < len(rows)
            or (total and not rows) or page < 1 or
            any(not isinstance(x,dict) or not ('prdlstReportNo' in x or 'barcode' in x) for x in rows)):
        raise ValueError('Failed or incomplete HACCP response')
    return page, total, rows


def extract(text):
    """Use explicit nutrient basis only. No pack size or inferred zeros."""
    s = unicodedata.normalize('NFKC', str(text or '')).lower()
    # Refuse two-column labels, inequalities, and other uncertain quantities.
    if re.search(r'미만|이하|[<>~≤≥]|(?<=\d),(?=\d)', s):
        return None
    number = r'([0-9]+(?:\.[0-9]+)?)'
    bases = re.findall(r'(?<![\d.,+-])'+number+r'\s*(g|ml)\s*\)?\s*당', s)
    energy = re.findall(r'(?<![\d.,+-])'+number+r'\s*kcal\b', s)
    if len(bases) != 1 or len(energy) != 1:
        return None
    basis, unit = bases[0]
    s = re.sub(r'(?:포화|트랜스)\s*지방', '기타지질', s)
    n = {}
    for key, label in [('c','탄수화물'),('p','단백질'),('f','지방')]:
        values = re.findall(r'(?<![가-힣])'+label+r'\s*[:=]?\s*'+number+r'\s*g\b', s)
        if len(values) != 1:
            return None
        n[key] = float(values[0])
    qty, kcal = float(basis), float(energy[0])
    if not 0 < qty <= 10000 or not check_nutrition(qty, unit, kcal, n):
        return None
    return (qty, unit, kcal, n['c'], n['p'], n['f'])


def assess(target, rows):
    result = {k:target[k] for k in FIELDS[:7]}
    def finish(status, reason):
        return dict(result, status=status, reason=reason)
    if rows is None:
        return finish('미조회', '인증키 미확인 또는 조회 미완료')
    same = [r for r in rows if gtin14(str(r.get('barcode') or '')) == target['gtin14']]
    if not same:
        if any(not gtin14(str(r.get('barcode') or '')) for r in rows):
            return finish('결측', '바코드 누락 또는 검증 실패')
        return finish('보고번호 내 미일치', '해당 보고번호 응답에 동일 바코드 없음')
    profiles, issues = set(), set()
    for row in same:
        if str(row.get('prdlstReportNo') or '').strip() != target['report_no']:
            issues.add('보고번호')
        if normalized(row.get('prdlstNm')) != normalized(target['name']):
            issues.add('제품명')
        if not company(target['manufacturer']) or company(row.get('manufacture') or '') != company(target['manufacturer']):
            issues.add('제조사 표기')
        profiles.add(extract(row.get('nutrient')))
    if issues:
        if None in profiles:
            issues.add('영양값 결측')
        return finish('오매칭 검토', ' · '.join(sorted(issues)))
    if None in profiles:
        return finish('결측', '영양값 또는 기준량 확인 불가')
    if len(profiles) != 1:
        return finish('오매칭 검토', '동일 바코드에 서로 다른 영양값')
    result.update(zip(FIELDS[9:], profiles.pop()))
    if target['retired']:
        return finish('종료 이력 보류', '생산 종료 또는 폐업 이력')
    return finish('신규 영양값 후보', '포장 대조 필요')


def lookup(session, key, report):
    found, total = [], None
    for page in range(1, 11):
        response = session.get(URL, params=dict(ServiceKey=key, returnType='json',
            pageNo=page, numOfRows=100, prdlstReportNo=report),
            timeout=(6, 25), allow_redirects=False)
        if response.status_code != 200:
            raise ValueError('HACCP unavailable')
        current, count, rows = parse_page(response.content)
        if current != page or total not in (None, count) or len(found)+len(rows) > count:
            raise ValueError('Incomplete pagination')
        if any(str(x.get('prdlstReportNo') or '').strip() != report for x in rows):
            raise ValueError('Unexpected report scope')
        total = count
        found.extend(rows)
        if len(found) == total:
            return found
    raise ValueError('Too many pages')


def export(path, rows):
    with path.open('w', newline='', encoding='utf-8-sig') as f:
        writer = csv.DictWriter(f, fieldnames=FIELDS)
        writer.writeheader()
        for row in rows:
            writer.writerow({k: ("'"+v if isinstance(v,str) and v.lstrip().startswith(
                ('=', '+', '-', '@')) else v) for k,v in row.items()})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--live', action='store_true', help='Use an approved HACCP_SERVICE_KEY')
    args = parser.parse_args()
    example, targets = read_pilot()
    OUT.mkdir(parents=True, exist_ok=True)
    export(OUT/'guide-example.csv', [assess(example, parse_page(EXAMPLE)[2])])
    results = [assess(row, None) for row in targets]
    failed = False
    if args.live:
        import requests
        key = unquote(os.environ.get('HACCP_SERVICE_KEY','').strip())
        if not key:
            raise SystemExit('HACCP_SERVICE_KEY is not configured')
        with requests.Session() as session:
            for i, row in enumerate(targets):
                try:
                    results[i] = assess(row, lookup(session, key, row['report_no']))
                except (requests.RequestException, ValueError, TypeError, KeyError, AttributeError, ET.ParseError):
                    # Never print a transport exception: it may contain the API key.
                    failed = True
                    break
                time.sleep(.15)
    path = OUT/('live.csv' if args.live else 'pilot-ready.csv')
    export(path, results)
    print(path.name, dict(Counter(r['status'] for r in results)))
    if failed:
        raise SystemExit('HACCP query interrupted. Unfinished rows are marked unqueried.')


if __name__ == '__main__':
    main()
