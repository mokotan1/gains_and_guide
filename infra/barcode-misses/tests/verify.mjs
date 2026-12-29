// Offline, synthetic PostgreSQL instance. No URL or external service is used.
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';

const require = createRequire(new URL('../../../build/records-test/package.json', import.meta.url));
const { PGlite } = require('@electric-sql/pglite');
const sql = file => readFileSync(new URL('../' + file, import.meta.url), 'utf8');
const db = new PGlite();
const gtin = '00016000275287';
const record = (code, platform = 'app', method = 'scan') => db.query(
  'select public.record_barcode_miss($1,$2,$3)', [code, platform, method]
);
const report = () => db.query(sql('report.sql'));
const denied = operation => assert.rejects(operation, { code: '42501' });
const readRaw = () => db.query('select * from barcode_misses.daily_counts');
const as = role => db.exec('reset role; set role ' + role);

try {
  await db.exec('create role anon; create role authenticated; create role service_role; create role supabase_read_only_user;');
  await db.exec(sql('../../supabase/migrations/20261223075034_private_barcode_misses.sql'));

  for (const role of ['anon', 'authenticated']) {
    await as(role);
    await denied(() => record(gtin));
    await denied(report);
    await denied(readRaw);
  }
  await as('service_role');
  await denied(readRaw);
  await denied(report);
  await denied(() => db.exec('delete from barcode_misses.daily_counts'));
  await denied(() => db.exec("insert into barcode_misses.daily_counts values (current_date,'00016000275287','app','scan',10)"));
  for (const invalid of [[null], ['00000000000000'], ['00016000275288'], ['016000275287'],
    ['0001600027528x'], [gtin, 'other'], [gtin, null], [gtin, 'app', null], [gtin, 'web', 'paste']]) {
    await assert.rejects(() => record(...invalid), { code: '22023' });
  }
  await record(gtin);
  await record(gtin);
  await record(gtin, 'web', 'manual');
  await record('03017620422003', 'app', 'manual');

  await db.exec('reset role');
  const today = "(statement_timestamp() at time zone 'Asia/Seoul')::date";
  await db.exec(`insert into barcode_misses.daily_counts values
    (${today} - 29,'00016000275287','web','scan',1),
    (${today} - 30,'00016000275287','app','manual',99)`);
  assert.deepEqual((await readRaw()).fields.map(f => f.name),
    ['local_date','gtin14','platform','input_method','miss_count']);

  await as('supabase_read_only_user');
  await denied(() => record(gtin));
  await denied(readRaw);
  assert.equal((await db.query(`select count(*)::int as n from barcode_misses.daily_report
    where gtin14=$1 and local_date=${today} and platform='app' and input_method='scan'
      and miss_count=2 and last_seen_date=${today}`, [gtin])).rows[0].n, 1);
  const { rows } = await report();
  assert.equal(rows.length, 2);
  assert.equal(rows[0].gtin14, gtin);
  assert.deepEqual(['misses','app','web','scan','manual'].map(k=>Number(rows[0][k])), [4,2,2,3,1]);
  assert.equal(Number(rows[1].misses), 1);
  assert.deepEqual((await db.query(sql('daily.sql'))).rows, []);
  await as('postgres');
  await db.exec(`insert into barcode_misses.daily_counts values
    (${today} - 1,'00016000275287','web','manual',3),
    (${today} - 1,'03017620422003','app','scan',2)`);
  await as('supabase_read_only_user');
  const daily = (await db.query(sql('daily.sql'))).rows;
  assert.equal(daily.length, 2);
  assert.deepEqual(['misses','misses_30d','total_misses','total_app','total_web','total_scan','total_manual']
    .map(k=>Number(daily[0][k])), [3,103,5,2,3,2,3]);
  console.log('PASS private roles, GTIN, daily counts, KST dates and 30-day owner report');
} finally {
  await db.close();
}
