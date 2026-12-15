"""Export the bundled public MFDS snapshot in bounded JSON Lines chunks for Supabase."""
import argparse
import base64
import gzip
import json
import pathlib
import shutil
import sqlite3
import zlib

ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'assets/data/mfds_foods.sqlite.gz'
DATABASE = ROOT / 'build/mfds-public.sqlite'


def snapshot():
    DATABASE.parent.mkdir(exist_ok=True)
    if not DATABASE.exists() or SOURCE.stat().st_mtime > DATABASE.stat().st_mtime:
        with gzip.open(SOURCE) as source, DATABASE.open('wb') as target:
            shutil.copyfileobj(source, target)
    return sqlite3.connect(DATABASE.as_uri() + '?mode=ro', uri=True)


def export(db, start, limit):
    rows = db.execute('select * from foods where rowid >= ? order by rowid limit ?', (start, limit))
    for row in rows:
        data = [*row[:-1], base64.b64encode(zlib.compress(row[-1].encode())).decode()]
        print(json.dumps(data, ensure_ascii=False, separators=(',', ':'), allow_nan=False))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('start', type=int)
    parser.add_argument('limit', type=int)
    args = parser.parse_args()
    export(snapshot(), args.start, args.limit)
