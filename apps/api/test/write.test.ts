import assert from 'node:assert/strict';
import { test } from 'node:test';
import { ApiError, type Database } from '../src/contract.js';
import { submitLift, updateProfile } from '../src/write.js';
import { testDatabase } from './database.js';

const subject = 'synthetic-a';

function apiError(status: number, message: RegExp) {
  return (error: unknown) => error instanceof ApiError && error.status === status && message.test(error.message);
}

async function addSeason(db: Database, slug: string): Promise<string> {
  const [season] = await db.query<{ id: string }>(`
    insert into public.strength_seasons (slug, name, starts_at, ends_at, is_active)
    values ($1, $1, now() - interval '1 day', now() + interval '1 day', true)
    returning id
  `, [slug]);
  return season!.id;
}

test('profile updates preserve omitted fields and enforce opt-in and alias rules', async t => {
  const db = await testDatabase();
  t.after(() => db.close());
  const profile = await updateProfile(db, subject, {});
  assert.deepEqual(profile, {
    display_alias: '리프터-6CB2',
    competition_opted_in: false,
    leaderboard_opt_in: false,
    opted_in_at: null,
    body_weight_kg: null,
  });
  await assert.rejects(updateProfile(db, subject, { leaderboard_opt_in: false }), apiError(400, /visibility requires/));
  await assert.rejects(updateProfile(db, subject, { display_alias: 'A' }), apiError(400, /2\.\.24/));
  await assert.rejects(updateProfile(db, subject, { display_alias: 'A B' }), apiError(400, /may only contain/));

  const optedIn = await updateProfile(db, subject, {
    display_alias: '  Alpha_1  ', competition_opted_in: true, leaderboard_opt_in: true, body_weight_kg: 79.5,
  });
  assert.equal(optedIn.display_alias, 'Alpha_1');
  assert.equal(optedIn.leaderboard_opt_in, true);
  assert.ok(optedIn.opted_in_at);
  assert.equal(optedIn.body_weight_kg, 79.5);
  assert.deepEqual(await updateProfile(db, subject, { body_weight_kg: null }), optedIn);
  await assert.rejects(updateProfile(db, 'synthetic-b', { display_alias: 'alpha_1' }), apiError(409, /already taken/));

  const reset = await updateProfile(db, subject, {
    display_alias: '  ', competition_opted_in: false, leaderboard_opt_in: false,
  });
  assert.deepEqual(reset, { ...profile, body_weight_kg: 79.5 });
  const resumed = await updateProfile(db, subject, { competition_opted_in: true });
  assert.equal(resumed.leaderboard_opt_in, false);
  assert.ok(resumed.opted_in_at);
});

test('submission enforces opt-in, lift caps, weekly growth and concurrent daily limits', async t => {
  const db = await testDatabase();
  t.after(() => db.close());
  const season = await addSeason(db, 'synthetic-season');
  const lift = { lift_type: 'bench', weight_kg: 100, reps: 3, session_date: '2026-01-02' } as const;
  await assert.rejects(submitLift(db, subject, season, lift), apiError(400, /opt-in required/));
  await updateProfile(db, subject, { competition_opted_in: true, leaderboard_opt_in: false });
  await assert.rejects(submitLift(db, subject, season, { ...lift, weight_kg: 301 }),
    apiError(400, /plausible cap \(300\.0 kg\)/));

  const first = await submitLift(db, subject, season, lift);
  assert.equal(first.estimated_1rm_kg, 110);
  assert.equal(first.session_date, lift.session_date);
  assert.equal(first.source, 'manual');
  assert.equal(first.verification_status, 'self_reported');
  await assert.rejects(submitLift(db, subject, season, { ...lift, weight_kg: 111 }),
    apiError(400, /weekly limit/));

  const simultaneous = await Promise.allSettled([
    submitLift(db, subject, season, lift),
    submitLift(db, subject, season, lift),
    submitLift(db, subject, season, lift),
  ]);
  assert.equal(simultaneous.filter(result => result.status === 'fulfilled').length, 2);
  const [failure] = simultaneous.filter(result => result.status === 'rejected');
  assert.ok(apiError(400, /maximum 3 submissions/)(failure!.reason));

  const [, squat] = await Promise.all([
    submitLift(db, subject, await addSeason(db, 'other-season'), lift),
    submitLift(db, subject, season, { lift_type: 'squat', weight_kg: 1.875, reps: 4 }),
  ]);
  assert.equal(squat.estimated_1rm_kg, 2.12);
  assert.match(squat.session_date, /^\d{4}-\d{2}-\d{2}$/);
});

test('weekly baseline excludes stale and non-countable submissions', async t => {
  const db = await testDatabase();
  t.after(() => db.close());
  const season = await addSeason(db, 'synthetic-window');
  await updateProfile(db, subject, { competition_opted_in: true });
  await db.query(`
    insert into public.strength_lift_entries (
      subject, season_id, lift_type, weight_kg, reps, estimated_1rm_kg, verification_status, submitted_at
    ) values
      ($1, $2, 'deadlift', 200, 3, 220, 'self_reported', now() - interval '8 days'),
      ($1, $2, 'deadlift', 180, 3, 198, 'rejected', now() - interval '2 days'),
      ($1, $2, 'deadlift', 100, 3, 110, 'verified', now() - interval '2 days')
  `, [subject, season]);
  await assert.rejects(submitLift(db, subject, season, { lift_type: 'deadlift', weight_kg: 122, reps: 3 }),
    apiError(400, /weekly limit/));
  const allowed = await submitLift(db, subject, season, { lift_type: 'deadlift', weight_kg: 110, reps: 3 });
  assert.equal(allowed.estimated_1rm_kg, 121);
});
