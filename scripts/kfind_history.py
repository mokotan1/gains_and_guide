"""Extract selected columns of the official K-FIND historical processed-food releases.

Keep the downloaded files local. The 2021 release is a zip of eight workbooks.
"""
import csv
import html
import io
from pathlib import Path
import re
import xml.etree.ElementTree as ET
import zipfile

BASE = Path(__file__).resolve().parents[1] / 'build/barcode-enrich'
COLUMNS = 'food_code,name,maker,category,report,basis,kcal,p,f,c'.split(',')


def records(archive, old):
    strings = []
    if not old:
        strings = [''.join(node.itertext()) for node in ET.fromstring(archive.read('xl/sharedStrings.xml'))]
    fields = 'C F H J K L O Q R S'
    if not old:
        with archive.open('xl/worksheets/sheet1.xml') as sheet:
            header = sheet.read(200000).split(b'</row>')[0]
        by_name = {strings[int(v)].replace(' ', ''): col.decode() for col, v in
                   re.findall(rb'<c r="([A-Z]+)1"[^>]*><v>([0-9]+)</v>', header)}
        fields = ' '.join([by_name.get('품목제조보고번호', by_name.get('품목보고번호')) if key == 'report'
                           else by_name[key] for key in ('식품코드','식품명','제조사명','대표식품명','report',
                                                        '영양성분함량기준량','에너지(kcal)','단백질(g)','지방(g)','탄수화물(g)')])
    keys = fields.encode().split()
    pattern = re.compile(rb'<c r="(' + b'|'.join(keys) + rb')\d+"([^>]*?)(?<!/)>(?:<v>([^<]*)</v>|<is><t[^>]*>([^<]*)</t>)')
    pending = b''
    with archive.open('xl/worksheets/sheet1.xml') as stream:
        first = True
        while block := stream.read(1 << 20):
            *rows, pending = (pending + block).split(b'</row>')
            for row in rows:
                values = {key: strings[int(v)] if b't="s"' in attrs else html.unescape((v or text).decode())
                          for key, attrs, v, text in pattern.findall(row)}
                data = [values.get(k, '').strip() for k in keys]
                if first:
                    first = False
                    if data[0:2] != ['식품코드', '식품명'] or not all(
                        title in cell for title, cell in zip(('에너지','단백질','지방','탄수화물'),data[6:])):
                        raise ValueError(data)
                    continue
                if old:
                    data[4:6] = ['', data[4]+data[5]]
                if data[0]:
                    yield data


def extract(path):
    old = path.name.startswith('2021')
    temp = path.with_suffix('.csv.tmp')
    with zipfile.ZipFile(path) as outer, temp.open('w', newline='', encoding='utf8') as out:
        w = csv.writer(out)
        w.writerow(COLUMNS)
        if old:
            for name in outer.namelist():
                if name.endswith('.xlsx'):
                    with zipfile.ZipFile(io.BytesIO(outer.read(name))) as inner:
                        w.writerows(records(inner, True))
        else:
            w.writerows(records(outer, False))
    temp.replace(path.with_suffix('.csv'))
    print(path.name, 'extracted', flush=True)


if __name__ == '__main__':
    for source in sorted(BASE.glob('20??-??-??.xlsx')):
        if not source.with_suffix('.csv').exists():
            extract(source)
