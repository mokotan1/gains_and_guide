"""Build a read-only C005 exception index from the pinned offline snapshots.

Only the public catalogue and C005 are used. This never upgrades an ambiguous
row to 'found'. A reference always needs confirmation against the package.
"""
import json
from collections import defaultdict
from contextlib import closing
import sqlite3

import build_c005 as c005

SOURCE = c005.ROOT / 'build/c005-work'
DELTA = c005.ROOT / 'build/c005-repair/additions.jsonl'
INDEX = c005.ROOT / 'supabase/functions/products/reviews.json'

# Compare the whole remaining name. Never remove flavour, size, grain or
# nutrient terms. Each prefix is scoped to a specific maker and report.
PREFIXES = {
    '오뚜기': ('맛있는', '맛있는오뚜기컵밥', '맛있는컵밥', '오뚜기'),
    '오뚜기에스에프': ('오뚜기',),
    '씨제이제일제당': ('맛있는',),
    '동서식품': ('맥심', 'maxim'),
    '롯데칠성음료': ('델몬트',),
}


def reviewed_alias(rows, foods):
    if len(rows) != 1 or len(foods) != 1:
        return False
    row, food = rows[0], foods[0]
    if not row.active or not food.usable or row.report != food.report:
        return False
    a, maker = c005.identity(row)
    b, other = c005.identity(food)
    if maker != other or min(len(a), len(b)) < 3:
        return False
    return any(a == prefix + b or b == prefix + a for prefix in PREFIXES.get(maker, ()))


def distinct_choices(rows, expanded):
    # A report alone is insufficient. Every choice must match a live name and
    # maker independently. Do not present indistinguishable label variants.
    options = {}
    for row in rows:
        if not row.active or not all(c005.identity(row)):
            continue
        for food in expanded.get(row.report, ()):
            if not food.usable or c005.identity(food) != c005.identity(row):
                continue
            key = c005.identity(food)
            if key in options and options[key].profile != food.profile:
                return []
            options[key] = food
    return list(options.values()) if 2 <= len(options) <= 8 else []


def load_conflicts():
    base = SOURCE / 'mapping.jsonl'
    for path, expected in (
        (base, 'da532ca498b7c09e1b68a046b1160a6162c2c8ee79ff65dce561b24de8005335'),
        (DELTA, 'cc1a6a34292a1d4ad5d20fc06d239248f41598e0ceec8c6a6bf86909bb939468'),
        (c005.PROCESSED, 'a586d9a40a714ba8706a2bebfafd597bca8c1dfb1188ccd7fe71d1c4e6e1fdfe'),
        (c005.DATABASE, '1fe4ba950f9eda7a46bcd5e4d38f10f46858db746d7663140c99dd3f3be0b359'),
    ):
        if c005.sha256_file(path) != expected:
            raise ValueError(f'Unexpected snapshot: {path}')
    with DELTA.open(encoding='utf8') as src:
        repaired = {item['gtin14'] for item in map(json.loads, src)}
    with base.open(encoding='utf8') as src:
        return {r['gtin14']: r['report_no'] for r in map(json.loads, src)
                if r['status'] == 'ambiguous' and r['gtin14'] not in repaired}


def main():
    conflicts = load_conflicts()
    groups = defaultdict(list)
    for r in c005.read_archive(SOURCE, offline=True):
        g = c005.gtin14(r['BAR_CD'])
        if g in conflicts:
            groups[g].append(c005.Record(r['PRDLST_REPORT_NO'].strip(), r['PRDLST_NM'],
                                         r['BSSH_NM'], r['END_DT'], r['CLSBIZ_DT'], r['PRDLST_DCNM']))
    direct, expanded, _ = c005.repair_index()
    mismatches, choices, foods = {}, {}, {}
    for g, report in sorted(conflicts.items()):
        rows = groups[g]
        if c005.original_reason(rows, direct) == 'name_mismatch':
            options = expanded.get(report, ())
            candidate = options[0] if reviewed_alias(rows, options) else None
            mismatches[g] = [report, candidate.code if candidate else None]
            if candidate:
                foods[candidate.code] = candidate
        else:
            options = distinct_choices(rows, expanded)
            if options:
                choices[g] = [report, sorted(f.code for f in options)]
                foods.update((f.code, f) for f in options)

    # Keep the original nutrient basis. A pack or multipack weight is never
    # the quantity eaten and must not replace the label's reference quantity.
    labels = {}
    with closing(sqlite3.connect(c005.DATABASE.as_uri() + '?mode=ro', uri=True)) as db:
        for code, food in sorted(foods.items()):
            basis, unit, kcal, raw = db.execute(
                'select basis,unit,kcal,nutrients from foods where code=?', (code,)).fetchone()
            n = json.loads(raw)
            labels[code] = dict(name=food.name.strip(), manufacturer=food.maker.strip(),
                                category='', retired=False, nutrition=dict(
                                    match='report', year=2026, basis=basis, unit=unit, kcal=kcal,
                                    nutrients={k:n[k] for k in ('c','p','f')}))
    if len(conflicts) != 15400 or len(mismatches) != 1893:
        raise ValueError('Unexpected C005 conflicts')
    with INDEX.open('w', encoding='utf8', newline='\n') as out:
        parts = []
        for key, items in [('mismatches', mismatches), ('choices', choices), ('labels', labels)]:
            lines = [json.dumps(k) + ':' + json.dumps(v, ensure_ascii=False, separators=(',', ':'))
                     for k, v in items.items()]
            parts.append(json.dumps(key) + ':{\n' + ',\n'.join(lines) + '\n}')
        out.write('{\n' + ',\n'.join(parts) + '\n}\n')
    print('aliases', sum(bool(c) for _, c in mismatches.values()),
          'multi', len(choices), 'labels', len(labels))


if __name__ == '__main__':
    main()
