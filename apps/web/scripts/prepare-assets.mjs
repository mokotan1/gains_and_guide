import { copyFile, mkdir, mkdtemp, readFile, rmdir, unlink, writeFile } from 'node:fs/promises';
import { DatabaseSync } from 'node:sqlite';
import { gunzipSync, gzipSync } from 'node:zlib';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { buildApiOrigin, buildTarget } from './build-target.ts';

const preview = buildTarget(process.env) === 'preview';
const root = new URL('../../../', import.meta.url);
const out = new URL('../public/generated/', import.meta.url);
const read = async (path) => JSON.parse(await readFile(new URL(path, root), 'utf8'));
const { exercises } = await read('assets/data/exercises.json');
const names = await read('apps/web/scripts/exercise_name_ko.json');

// Only publish the fields needed by the exercise picker.
const catalog = exercises.map(({ name }) => ({ id: name, name: names[name] }));
if (
  !catalog.length ||
  catalog.some((x) => !x.id || !x.name) ||
  new Set(catalog.map((x) => x.id)).size !== catalog.length
) {
  throw new Error('Invalid exercise catalog');
}
await mkdir(out, { recursive: true });
await copyFile(new URL('assets/images/training_hero.webp', root), new URL('training.webp', out));
await writeFile(new URL('exercises.json', out), JSON.stringify(catalog));
console.log('Prepared', catalog.length, 'exercises');

// Use only the tracked public catalog. Never copy a device database or SQLite to public/.
let foodApi = {};
if (!preview && !buildApiOrigin(process.env)) {
  const defaults = await readFile(new URL('lib/core/config/food_api_defaults.dart', root), 'utf8');
  const origin = defaults.match(/'(https:\/\/[a-z0-9]+\.supabase\.co)\/functions\/v1'/)?.[1];
  const key = defaults.match(/'(sb_publishable_[\w-]+)'/)?.[1];
  if (!origin || !key) throw new Error('Missing public MFDS configuration');
  foodApi = { origin, key };
}
await writeFile(new URL('food-api.json', out), JSON.stringify(foodApi));
const folder = await mkdtemp(join(tmpdir(), 'gg-catalog-'));
const path = join(folder, 'seed.sqlite');
try {
  await writeFile(path, gunzipSync(await readFile(new URL('assets/data/mfds_seed.sqlite.gz', root))));
  const db = new DatabaseSync(path, { readOnly: true });
  try {
    const rows = db
      .prepare(
        `SELECT code,name,unit,basis,kcal,portion,manufacturer,
      source_date,groups,stores,search_name,search_alias,nutrients FROM foods ORDER BY rowid`,
      )
      .all();
    const foods = rows.map(({ nutrients, ...row }) => ({
      ...row,
      nutrients: JSON.parse(nutrients || '{}'),
    }));
    await writeFile(new URL('foods.gz', out), gzipSync(JSON.stringify(foods)));
    console.log('Prepared', foods.length, 'public food references');
  } finally {
    db.close();
  }
} finally {
  await unlink(path).catch((e) => {
    if (e.code !== 'ENOENT') throw e;
  });
  await rmdir(folder);
}
