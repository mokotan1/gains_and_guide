// Exercise the exact release SQL against an in-memory PostgreSQL instance only.
// Dependencies come from apps/api. No production connection or credentials.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { tmpdir } = require('node:os');
const { PGlite } = require(require.resolve('@electric-sql/pglite', {
  paths: [path.resolve(__dirname, '../../../apps/api')],
}));

const read = file => fs.readFileSync(file, 'utf8');
const migration = file => read(path.resolve(__dirname, '../../../supabase/migrations', file));
const menus = JSON.parse(read(path.join(__dirname, 'menus.json')));

async function test() {
  const db = await PGlite.create();
  const temp = fs.mkdtempSync(path.join(tmpdir(), 'franchise-release-'));
  const output = path.join(temp, 'sql');
  const query = async sql => (await db.query(sql)).rows;
  const count = async () => Number((await query('select count(*) n from public.mfds_food_catalog'))[0].n);
  try {
    execFileSync(process.env.PYTHON || 'python', [path.join(__dirname, 'render.py'), '--output', output]);
    const apply = read(path.join(output, 'apply.sql'));
    const rollback = read(path.join(output, 'rollback.sql'));
    await db.exec('create role anon; create role authenticated;');
    await db.exec(migration('20261215083800_mfds_food_catalog.sql'));
    // Reproduce the original count and highest id using synthetic rows.
    await db.exec(`
      insert into public.mfds_food_catalog
      select i, 'S-'||i, 'test', 't', null, 2, 0, 100, 'g', 123, 42, 'manual', null, null, 'eJyrrgUAAXUA+Q=='
      from generate_series(1,358532) i
    `);
    await db.exec(migration('20261215085100_index_mfds_search.sql'));
    await db.exec(apply);
    assert.equal(await count(), 358664);
    await db.exec(apply);
    assert.equal(await count(), 358664);
    for (const row of menus) {
      const result = await db.query('select item from public.search_mfds($1,2,0,0)', [row.search_name]);
      assert.deepEqual(result.rows[0].item, row);
      assert.equal(result.rows.filter(x => x.item.code === row.code).length, 1);
    }
    await db.exec('update public.mfds_food_catalog set portion=12.25 where rid=358533');
    await assert.rejects(db.exec(rollback), /rollback cancelled/);
    await assert.rejects(db.exec(apply), /catalog changed/);
    assert.equal(await count(), 358664);
    assert.equal((await query('select portion from public.mfds_food_catalog where rid=358533'))[0].portion, 12.25);
    await db.exec('update public.mfds_food_catalog set portion=basis where rid=358533');
    await db.exec(rollback);
    assert.equal(await count(), 358532);
    assert.equal((await query('select portion from public.mfds_food_catalog where rid=358532'))[0].portion, 42);
    assert.equal((await query("select item from public.search_mfds('샐러디',0,0,0)")).length, 0);
    console.log('PASS: 132 exact menu searches, repeat, manual edit protection and rollback');
  } finally {
    await db.close();
    for (const file of ['apply.sql', 'rollback.sql']) {
      fs.rmSync(path.join(output, file), { force: true });
    }
    if (fs.existsSync(output)) fs.rmdirSync(output);
    fs.rmdirSync(temp);
  }
}
test().catch(error => {
  console.error(error.message.slice(0, 500));
  process.exitCode = 1;
});
