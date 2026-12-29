"""Build the offline barcode workbench from public data only."""
import base64
from collections import Counter
import gzip
import hashlib
import html
import json
import sqlite3
import tarfile
from contextlib import closing
from build_c005 import ROOT, check_nutrition, gtin14

BUILD = ROOT / 'build'
UI = ROOT / 'scripts/barcode_viewer'
OUT = ROOT / 'outputs/barcode-viewer.html'
ZXING = BUILD / 'barcode-viewer-deps/zxing-library-0.21.3.tgz'
SHA512 = ('8591ea15ed89c87fd9c6f889668b198d5fb6b3a103498d0edb847e1509a55990'
          '595cff48a8ca3b4b79dbdfed8b056c687494244aeadd4069ea13b297aab620a3')


def lines(path):
    with (BUILD / path).open(encoding='utf8') as f:
        for line in f:
            yield json.loads(line)


def label(d):
    n = d.get('nutrition')
    return [d['name'], d['manufacturer'], d['category'], int(d['retired']),
            profile(n, n['year'], n['match']) if n else None]


def profile(d, date, match):
    return [d['basis'], d['unit'], d['kcal'], *(d['nutrients'].get(k) for k in 'cpf'), date, match]


def catalog():
    mapping = {r['gtin14']: r for r in lines('c005-work/mapping.jsonl')}
    for r in lines('c005-repair/additions.jsonl'):
        key = r['gtin14']
        assert mapping[key]['status'] != 'found' and r['status'] == 'found'
        mapping[key] = r
    assert len(mapping) == 228037
    reviews = json.loads((ROOT / 'supabase/functions/products/reviews.json').read_text('utf8'))
    labels = {k: label(v) for k, v in reviews['labels'].items()}
    details = {d['gtin14']: label(d) for d in lines('barcode-enrich/details.jsonl')}
    # Names are useful for manual comparison even where assigning nutrition is unsafe.
    raw = {}
    for part in sorted((BUILD / 'c005-work').glob('records-*.jsonl.gz')):
        with gzip.open(part, 'rt', encoding='utf8') as f:
            for line in f:
                d = json.loads(line)
                key = gtin14(d['BAR_CD'])
                if key and (mapping[key]['status'] == 'ambiguous' or
                            key not in details and mapping[key]['status'] == 'incomplete'):
                    v = [d['PRDLST_NM'], d['BSSH_NM'], d['PRDLST_DCNM'],
                         int(bool(d['END_DT'] or d['CLSBIZ_DT'])), None]
                    group = raw.setdefault(key, [])
                    if v not in group:
                        group.append(v)
    foods = {}
    with closing(sqlite3.connect((BUILD / 'mfds-public.sqlite').as_uri() + '?mode=ro', uri=True)) as db:
        for k in sorted({r['food_code'] for r in mapping.values() if r['status'] == 'found'}):
            row = db.execute('''SELECT name, manufacturer, basis, unit, kcal, nutrients, source_date
                FROM catalog_foods JOIN catalog_nutrients ON nutrient_id=id WHERE code=?''', (k,)).fetchone()
            if not row:
                raise ValueError(f'Missing catalog entry {k}')
            name, maker, basis, unit, kcal, nutrients, date = row
            values = json.loads(nutrients)
            # Keep the official figures, but flag profiles outside the existing review filter.
            match = 'exact' if check_nutrition(basis, unit, kcal, values) else 'check'
            p = profile(dict(basis=basis, unit=unit, kcal=kcal, nutrients=values), date, match)
            foods[k] = [name, maker or '', '', 0, p]
    for code, r in sorted(mapping.items()):
        assert gtin14(code) == code
        status = r['status']
        if status == 'found':
            food = foods[r['food_code']]
            yield [code, 'check' if food[4][-1] == 'check' else 'found', [food]]
        elif status == 'incomplete':
            d = details.get(code)
            yield [code, 'hint' if d and d[4] else 'blank', [d] if d else raw.get(code, [])]
        else:
            assert status == 'ambiguous'
            alias = reviews['mismatches'].get(code)
            group = reviews['choices'].get(code)
            if alias and alias[0] == r['report_no'] and alias[1]:
                yield [code, 'alias', [labels[alias[1]]]]
            elif group and group[0] == r['report_no']:
                yield [code, 'choice', [labels[i] for i in group[1]]]
            else:
                yield [code, 'conflict', raw.get(code, [])]


def main():
    if hashlib.sha512(ZXING.read_bytes()).hexdigest() != SHA512:
        raise ValueError('Unexpected ZXing package')
    with tarfile.open(ZXING) as archive:
        js = archive.extractfile('package/umd/index.min.js').read().decode().split('//# sourceMappingURL')[0]
        license_text = archive.extractfile('package/LICENSE').read().decode()
    rows = list(catalog())
    for _, _, group in rows:
        for d in group:
            if not d[0].strip():
                d[0] = '제품명 미확인'
    counts = Counter(row[1] for row in rows)
    print(counts)
    assert counts['found'] + counts['check'] == 19994 and counts['alias'] == 157 and counts['choice'] == 418
    packed = gzip.compress(json.dumps(rows, ensure_ascii=False, allow_nan=False,
                                      separators=(',', ':')).encode(), compresslevel=6, mtime=0)
    data = base64.b64encode(packed).decode()
    page = (UI / 'index.html').read_text('utf8')
    for key, value in [('STYLE', (UI / 'viewer.css').read_text('utf8')),
                       ('MARK', (ROOT / 'apps/web/public/mark.svg').read_text('utf8')),
                       ('LIB', js), ('LICENSE', html.escape(license_text)),
                       ('APP', (UI / 'viewer.js').read_text('utf8')), ('DATA', data)]:
        assert page.count('@@' + key + '@@') == 1
        page = page.replace('@@' + key + '@@', value)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(page, encoding='utf8')
    print(OUT, OUT.stat().st_size)


if __name__ == '__main__':
    main()
