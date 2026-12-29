import assert from 'node:assert/strict';
import test from 'node:test';
import { leaderboard, recent, season } from '../src/read.js';
import { submitLift, updateProfile } from '../src/write.js';
import { createFixture, testDatabase } from './database.js';
import { seedCatalogFixture } from './catalog-fixture.js';

test('competition login supports the Worker queries with RLS and column grants', async t => {
  const db = await testDatabase();
  t.after(() => db.close());
  await db.query(`insert into public.strength_seasons (slug, name, starts_at, ends_at, is_active)
    values ('grants', 'Grants test', now() - interval '1 day', now() + interval '1 day', true)`);
  for (const table of ['user_profiles', 'strength_seasons', 'strength_profiles', 'strength_lift_entries']) {
    await db.query('alter table public.' + table + ' enable row level security');
  }
  await db.query('set role competition_worker');
  const active = await season(db);
  assert.ok(active);
  const subject = 'synthetic-grants-subject';
  const profile = await updateProfile(db, subject, {
    display_alias: 'grants-test', competition_opted_in: true, leaderboard_opt_in: true,
  });
  assert.equal(profile.competition_opted_in, true);
  for (const lift_type of ['squat', 'bench', 'deadlift'] as const) {
    await submitLift(db, subject, active.id, { lift_type, reps: 1, weight_kg: 50 });
  }
  assert.equal((await recent(db, subject, active.id, 4)).length, 3);
  assert.equal((await leaderboard(db, active.id, 10, 0)).total_eligible, 1);
  await assert.rejects(db.query('select display_name, metadata from public.user_profiles'), { code: '42501' });
  await assert.rejects(db.query('delete from public.strength_lift_entries'), { code: '42501' });
});

test('food login can read indexed catalog and count misses through the function', async t => {
  const db = await createFixture();
  t.after(() => db.close());
  const fixture = await seedCatalogFixture(db);
  await db.exec('set role foods_worker');
  const { rows } = await db.query<{ item: { code: string } }>('select item from public.search_mfds($1)', ['시험']);
  assert.deepEqual(rows.map(row => row.item.code), [fixture.code]);
  assert.equal((await db.query<{ status: string }>('select status from public.c005_barcode_map where gtin14 = $1', [
    fixture.barcode.padStart(14, '0'),
  ])).rows[0].status, 'found');
  await db.query('select public.record_barcode_miss($1, $2, $3)', ['04006381333931', 'app', 'scan']);
  await assert.rejects(db.query('select * from barcode_misses.daily_counts'), { code: '42501' });
  await assert.rejects(db.query('delete from public.mfds_food_catalog'), { code: '42501' });
  await assert.rejects(db.query('select * from public.user_profiles'), { code: '42501' });
  await db.exec('reset role');
  const counts = await db.query('select miss_count::int from barcode_misses.daily_counts');
  assert.deepEqual(counts.rows, [{ miss_count: 1 }]);
});
