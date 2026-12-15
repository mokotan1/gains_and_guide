"""Build the smaller offline cache for new installs (same IDs as Supabase)."""
import gzip
import shutil
import sqlite3
from pathlib import Path
from tempfile import TemporaryDirectory
from mfds_snapshot import ROOT, snapshot, DATABASE

source = snapshot()
workspace = TemporaryDirectory(dir=ROOT / 'build')
path = Path(workspace.name) / 'mfds-seed.sqlite'
out = sqlite3.connect(path)
for (sql,) in source.execute("select sql from sqlite_master where sql is not null"):
    out.execute(sql)
out.execute('attach ? as src', (str(DATABASE),))
out.execute('create temp table keep (rid integer primary key)')
out.execute("""insert into keep select rowid from src.catalog_foods
    where substr(code,1,1) in ('R','D') or stores<>0""")
for line in (ROOT / 'android/app/src/main/assets/food/dishes.txt').read_text(encoding='utf8').splitlines():
    name, _, *alternate = line.split('|')
    term = (alternate or [name])[0].replace(' ', '').replace('_', '').lower()
    if out.execute("select 1 from keep k join src.catalog_foods f on f.rowid=k.rid where instr(f.search_name,?) limit 1", (term,)).fetchone():
        continue
    rows = source.execute('''select rowid from catalog_foods where instr(search_name, ?)
        order by length(search_name),rowid limit 5''', (term,)).fetchall()
    if not rows:
        raise ValueError(name)
    out.executemany('insert or ignore into keep values (?)', rows)
# Preserve stable ranking IDs across offline and online pages.
columns = ','.join(r[1] for r in source.execute('pragma table_info(catalog_foods)'))
out.execute(f'insert into catalog_foods(rowid,{columns}) '
            'select rowid,* from src.catalog_foods where rowid in (select rid from keep)')
out.execute('insert into catalog_nutrients select * from src.catalog_nutrients where id in (select nutrient_id from catalog_foods)')
out.commit()
out.execute('vacuum')
print('Offline rows:', out.execute('select count(*) from foods').fetchone()[0])
out.close()
source.close()
with path.open('rb') as src, (ROOT / 'assets/data/mfds_seed.sqlite.gz').open('wb') as dest:
    with gzip.GzipFile(filename='', fileobj=dest, mode='wb', mtime=0) as target:
        shutil.copyfileobj(src, target)
workspace.cleanup()
