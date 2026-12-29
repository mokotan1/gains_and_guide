import { readFile } from 'node:fs/promises';
import { deflateSync } from 'node:zlib';
import type { PGlite } from '@electric-sql/pglite';

export async function seedCatalogFixture(db: PGlite) {
  for (const role of ['anon', 'authenticated', 'service_role', 'supabase_read_only_user']) {
    if (!(await db.query('select 1 from pg_roles where rolname = $1', [role])).rows.length) {
      await db.exec('create role ' + role);
    }
  }
  for (const migration of [
    '20261215083800_mfds_food_catalog.sql', '20261223074827_c005_barcode_catalog.sql',
    '20261223075034_private_barcode_misses.sql', '20261223081339_c005_product_details.sql',
  ]) {
    await db.exec(await readFile(new URL('../../../supabase/migrations/' + migration, import.meta.url), 'utf8'));
  }
  const packed = deflateSync(JSON.stringify({ su: 0, na: 12 })).toString('base64');
  await db.query(
    `insert into public.mfds_food_catalog
       (rid,code,name,search_name,groups,stores,basis,unit,kcal,nutrients_z)
     values (1,'P-FAKE','시험식품','시험식품',1,2,100,'g',0,$1)`,
    [packed],
  );
  await db.exec(await readFile(new URL(
    '../../../supabase/migrations/20261215085100_index_mfds_search.sql', import.meta.url,
  ), 'utf8'));
  await db.exec(`insert into public.c005_barcode_map values
    ('08801007001647','found','100','P-FAKE'),
    ('08801045890418','ambiguous','2001044505580',null)`);
  await db.exec(await readFile(new URL('../../../infra/worker/foods.sql', import.meta.url), 'utf8'));
  return { packed, code: 'P-FAKE', barcode: '8801007001647' };
}
