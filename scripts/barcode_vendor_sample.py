"""Create a repeatable, blind pilot for a prospective product database.

Inputs are public C005 identities with no Korean nutrition reference. Exclude
app events and any private records. Keep the answer key local.
"""
import csv
import hashlib
import json
from collections import defaultdict

from enrich_barcodes import BASE, lines


def main():
    pools = defaultdict(list)
    for row in lines(BASE/'details.jsonl'):
        if row['nutrition'] is None and row['manufacturer'] and row['gtin14'].startswith('0880'):
            pools[row['retired']].append(row)
    selected = []
    for retired in (False, True):
        ordered = sorted(pools[retired], key=lambda r: hashlib.sha256(r['gtin14'].encode()).digest())
        seen = set()
        for row in ordered:
            key = (row['name'], row['manufacturer'])
            if key in seen:
                continue
            selected.append(row)
            seen.add(key)
            if len(seen) == 150:
                break
        assert len(seen) == 150
    selected.sort(key=lambda r:r['gtin14'])
    assert len({r['gtin14'] for r in selected}) == 300
    with (BASE/'pilot-300.csv').open('w', encoding='ascii', newline='') as out:
        writer = csv.writer(out)
        writer.writerow(['ean13'])
        writer.writerows([r['gtin14'][1:]] for r in selected)
    with (BASE/'pilot-key.jsonl').open('w', encoding='utf8') as f:
        for r in selected:
            f.write(json.dumps(r, ensure_ascii=False)+'\n')
    print('300 distinct EAN-13s,',len(set(r['category'] for r in selected)), 'categories')


if __name__ == '__main__':
    main()
