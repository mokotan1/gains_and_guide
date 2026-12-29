"""Rebuild C005 display hints. These are not automatically confirmed products."""
from collections import Counter, defaultdict
import csv
import json
import re
import sqlite3

from build_c005 import (ROOT, DATABASE, PROCESSED, company, normalized, gtin14,
                        read_archive, report_numbers, check_nutrition, sha256_file)
from kfind_history import BASE

SOURCE = ROOT / 'build/c005-work'
REPAIR = ROOT / 'build/c005-repair'
RELEASES = ['2021-12-29','2024-11-06','2024-12-30','2025-03-31',
            '2025-12-29','2026-06-26','2026-10-29']


def lines(path):
    with path.open(encoding='utf8') as stream:
        for line in stream:
            yield json.loads(line)


def name_key(n, m):
    return normalized(n), company(m)


def profile(basis, kcal, p, f, c):
    match = re.fullmatch(r'(\d+(?:\.\d+)?)\s*(g|ml)', basis.lower())
    if not match:
        return None
    try:
        qty, kcal, p, f, c = map(float, (match[1], kcal, p, f, c))
    except (TypeError, ValueError):
        return None
    nutrients = dict(c=c, p=p, f=f)
    if not 0 < qty <= 10000 or not check_nutrition(qty, match[2], kcal, nutrients):
        return None
    return dict(basis=qty, unit=match[2], kcal=kcal, nutrients=nutrients)


def select_reference(rows, report, single_name):
    # A different registration number is not indirect evidence for the same SKU.
    exact = [x for x in rows if report and report in report_numbers(x[4])]
    if exact:
        choices, how = exact, 'report'
    elif single_name:
        choices = [x for x in rows if not x[4] or re.fullmatch(r'\d{4}_RD_\d+', x[4])]
        how = 'name'
    else:
        return None
    if len(choices) != 1 or (how == 'name' and len(rows) != 1):
        return None
    candidate = choices[0]
    ref = profile(*candidate[5:])
    return (dict(**ref, match=how), candidate[0]) if ref else None


def catalog_rows(date):
    if date == '2026-11-24':
        with PROCESSED.open(encoding='utf-8-sig', newline='') as f:
            for r in csv.DictReader(f):
                if r['수입여부'] == 'N':
                    yield [r[k] for k in ('식품코드','식품명','제조사명','대표식품명','품목제조보고번호',
                                          '영양성분함량기준량','에너지(kcal)','단백질(g)','지방(g)','탄수화물(g)')]
    else:
        with (BASE / (date+'.csv')).open(encoding='utf8', newline='') as f:
            rows = csv.reader(f)
            next(rows)
            yield from rows


def details(rows):
    live = [r for r in rows if not (r['END_DT'] or r['CLSBIZ_DT'])]
    relevant = live or rows
    identities = {name_key(r['PRDLST_NM'],r['BSSH_NM']) for r in relevant}
    names = {key[0] for key in identities}
    if len(names) != 1 or next(iter(names)) in ('', '-', '미상', '없음', '해당없음'):
        return None
    row = relevant[0]
    types = {r['PRDLST_DCNM'].strip() for r in relevant}
    maker = row['BSSH_NM'].strip() if len(identities) == 1 else ''
    if company(maker) in ('', '-', '미상', '없음', '해당없음'):
        maker = ''
    def clean(s):
        return re.sub(r'[\x00-\x1f\x7f]+', ' ', s).strip()
    return dict(name=clean(row['PRDLST_NM']), manufacturer=clean(maker),
                category=clean(types.pop()) if len(types)==1 else '', retired=not live, nutrition=None)


def main():
    base = {x['gtin14']:x for x in lines(SOURCE/'mapping.jsonl')}
    adds = {x['gtin14']:x for x in lines(REPAIR/'additions.jsonl')}
    if len(adds)!=820 or any(base[g]['status']=='found' for g in adds):
        raise ValueError('Check baseline repairs')
    wanted = {g for g,r in base.items() if r['status']=='incomplete' and g not in adds}
    assert len(wanted) == 192643
    group = defaultdict(list)
    distinct = defaultdict(set)
    for r in read_archive(SOURCE,offline=True):
        g = gtin14(r['BAR_CD'])
        if g in wanted:
            group[g].append(r)
        distinct[name_key(r['PRDLST_NM'],r['BSSH_NM'])].add(r['PRDLST_REPORT_NO'].strip())
    out, keys, evidence = {}, defaultdict(list), {}
    for g in sorted(wanted):
        d = details(group[g])
        if not d:
            continue
        key = name_key(d['name'],d['manufacturer'])
        out[g] = dict(gtin14=g, **d)
        if d['manufacturer'] and all(name_key(r['PRDLST_NM'],r['BSSH_NM'])==key for r in group[g]):
            keys[key].append(g)
    del group
    # Historic entries with a verified exact registration in the current DB.
    with sqlite3.connect(DATABASE.as_uri()+'?mode=ro',uri=True) as db:
        for row in lines(REPAIR/'historical-review.jsonl'):
            g = row['gtin14']
            if g not in out or not out[g]['retired']:
                continue
            b,u,k,n=db.execute('select basis,unit,kcal,nutrients from foods where code=?',
                               (row['candidate'],)).fetchone()
            n=json.loads(n)
            ref=profile(f'{b}{u}',k,n.get('p'),n.get('f'),n.get('c'))
            if ref:
                out[g]['nutrition']=dict(**ref,year=2026,match='report')
                evidence[g]=('2026-11-24', row['candidate'])
    for date in sorted(RELEASES+['2026-11-24'],reverse=True):
        options=defaultdict(list)
        for r in catalog_rows(date):
            key=name_key(r[1],r[2])
            if key in keys:
                options[key].append(r)
        for key, rows in options.items():
            for g in keys[key]:
                prev=out[g]['nutrition']
                if prev and prev['match']=='report':
                    continue
                picked=select_reference(rows,base[g]['report_no'],len(distinct[key])==1 and len(key[0])>=3)
                if not picked or (prev and picked[0]['match']=='name'):
                    continue
                out[g]['nutrition']=dict(**picked[0],year=int(date[:4]))
                evidence[g]=(date,picked[1])
    stats=Counter()
    with (BASE/'details.jsonl').open('w',encoding='utf8',newline='\n') as f:
        for g,d in out.items():
            ref=d['nutrition']
            stats[('retired' if d['retired'] else 'no_end_date')+'_'+(ref['match'] if ref else 'identity')]+=1
            f.write(json.dumps(d,ensure_ascii=False,separators=(',',':'),allow_nan=False)+'\n')
    with (BASE/'references.csv').open('w',newline='',encoding='utf8') as f:
        writer=csv.writer(f)
        writer.writerow(['gtin14','release','source_code','match','retired'])
        writer.writerows((g,*evidence[g],out[g]['nutrition']['match'],out[g]['retired']) for g in sorted(evidence))
    summary=dict(counts=stats,details=len(out),references=len(evidence),withheld=len(wanted)-len(out),
                 no_maker=sum(not d['manufacturer'] for d in out.values()),
                 releases=Counter(x[0] for x in evidence.values()),hash=sha256_file(BASE/'details.jsonl'))
    (BASE/'summary.json').write_text(json.dumps(summary,indent=2),encoding='utf8')
    print(summary)


if __name__=='__main__':
    main()
