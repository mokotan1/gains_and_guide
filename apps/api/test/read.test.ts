import assert from 'node:assert/strict'
import { test } from 'node:test'
import { leaderboard, profile, rank, recent, records, season } from '../src/read.js'
import { testDatabase } from './database.js'

test('strength reads preserve season selection, personal records and leaderboard eligibility', async (t) => {
  const db = await testDatabase()
  t.after(() => db.close())

  const current = '10000000-0000-0000-0000-000000000001'
  const past = '10000000-0000-0000-0000-000000000002'
  assert.equal(await season(db), null)
  await db.query(`
    insert into public.strength_seasons (id, slug, name, starts_at, ends_at, is_active) values
      ($1, 'current', 'Current', now() - interval '1 week', now() + interval '1 week', true),
      ($2, 'past', 'Past', '2020-01-01 09:00:00+09', '2020-01-31 00:00:00+00', false),
      ('10000000-0000-0000-0000-000000000003', 'future', 'Future',
       now() + interval '1 week', now() + interval '2 weeks', true),
      ('10000000-0000-0000-0000-000000000004', 'overlap', 'Overlap',
       now() - interval '2 weeks', now() + interval '1 week', true)
  `, [current, past])
  assert.equal((await season(db))?.id, current)
  assert.equal((await season(db, past))?.starts_at, '2020-01-01T00:00:00Z')
  assert.equal((await season(db, past))?.is_active, false)
  assert.equal(await season(db, '10000000-0000-0000-0000-000000000005'), null)
  assert.equal(await profile(db, 'no-profile'), null)
  assert.deepEqual(await leaderboard(db, current, 50, 0), { entries: [], total_eligible: 0 })

  await db.query(`
    insert into public.user_profiles (subject)
    values ('subject-a'), ('subject-b'), ('subject-hidden'), ('subject-incomplete')
  `)
  await db.query(`
    insert into public.strength_profiles
      (subject, display_alias, competition_opted_in, leaderboard_opt_in, opted_in_at, body_weight_kg)
    values
      ('subject-a', 'Alpha', true, true, now(), 70.25),
      ('subject-b', 'Beta', true, true, now(), null),
      ('subject-hidden', 'Hidden', true, false, now(), null),
      ('subject-incomplete', 'Incomplete', true, true, now(), null)
  `)
  const alpha = await profile(db, 'subject-a')
  assert.deepEqual(alpha, {
    display_alias: 'Alpha',
    competition_opted_in: true,
    leaderboard_opt_in: true,
    opted_in_at: alpha?.opted_in_at,
    body_weight_kg: 70.25,
  })
  assert.ok(alpha?.opted_in_at?.endsWith('Z'))

  await db.query(`
    insert into public.strength_lift_entries
      (subject, season_id, lift_type, weight_kg, reps, estimated_1rm_kg,
       source, verification_status, session_date, submitted_at)
    select p.subject, $1, l.lift_type, 75.25, 3, l.score,
           'manual', 'self_reported', '2020-01-01', '2020-01-01 12:00:00+00'
    from public.strength_profiles p
    cross join (values ('squat', 100.25), ('bench', 85.4), ('deadlift', 115.35)) l(lift_type, score)
    where p.subject <> 'subject-incomplete' or l.lift_type = 'squat'
  `, [current])
  await db.query(`
    insert into public.strength_lift_entries
      (subject, season_id, lift_type, weight_kg, reps, estimated_1rm_kg,
       source, verification_status, session_date, submitted_at)
    values
      ('subject-a', $1, 'squat', 200, 3, 220, 'manual', 'rejected', '2020-01-02', '2020-01-02 12:00:00.123456+00'),
      ('subject-a', $1, 'bench', 200, 3, 220, 'workout_log', 'from_workout_log', '2020-01-02', '2020-01-02 12:00:00+00'),
      ('subject-a', $1, 'deadlift', 100, 3, 110, 'workout_log', 'verified', '2020-01-02', '2020-01-02 10:00:00+00'),
      ('subject-a', $2, 'squat', 300, 3, 330, 'manual', 'verified', '2020-01-10', '2020-01-10 12:00:00+00')
  `, [current, past])

  const alphaRecords = await records(db, 'subject-a', current)
  assert.deepEqual(alphaRecords, {
    squat_1rm_kg: 100.25, bench_1rm_kg: 85.4, deadlift_1rm_kg: 115.35, total_1rm_kg: 301,
  })
  assert.deepEqual(await records(db, 'subject-a', past), {
    squat_1rm_kg: 330, bench_1rm_kg: null, deadlift_1rm_kg: null, total_1rm_kg: null,
  })
  assert.deepEqual(await records(db, 'no-profile', current), {
    squat_1rm_kg: null, bench_1rm_kg: null, deadlift_1rm_kg: null, total_1rm_kg: null,
  })
  assert.deepEqual(await recent(db, 'subject-a', current, 0), [])
  const recentLifts = await recent(db, 'subject-a', current, 2)
  assert.deepEqual(recentLifts.map((lift) => lift.verification_status), ['rejected', 'from_workout_log'])
  assert.deepEqual(recentLifts[0], {
    id: recentLifts[0]?.id,
    lift_type: 'squat',
    weight_kg: 200,
    reps: 3,
    estimated_1rm_kg: 220,
    source: 'manual',
    verification_status: 'rejected',
    session_date: '2020-01-02',
    submitted_at: '2020-01-02T12:00:00.123456Z',
  })

  assert.deepEqual(await leaderboard(db, current, 1, 0), {
    entries: [{ rank: 1, display_alias: 'Alpha', ...alphaRecords }],
    total_eligible: 2,
  })
  assert.deepEqual(await leaderboard(db, current, 1, 1), {
    entries: [{ rank: 2, display_alias: 'Beta', ...alphaRecords }],
    total_eligible: 2,
  })
  assert.deepEqual(await leaderboard(db, current, 1, 2), { entries: [], total_eligible: 2 })

  assert.deepEqual(await rank(db, 'subject-b', current), {
    ranked: true, rank: 2, display_alias: 'Beta', reason: null, total_participants: 2,
  })
  assert.deepEqual(await rank(db, 'no-profile', current), {
    ranked: false, rank: null, display_alias: null, reason: 'not_opted_in', total_participants: 2,
  })
  assert.deepEqual(await rank(db, 'subject-hidden', current), {
    ranked: false, rank: null, display_alias: 'Hidden', reason: 'leaderboard_hidden', total_participants: 2,
  })
  assert.deepEqual(await rank(db, 'subject-incomplete', current), {
    ranked: false, rank: null, display_alias: 'Incomplete', reason: 'incomplete_lifts', total_participants: 2,
  })

  await db.query(`
    update public.strength_profiles
    set competition_opted_in = false, leaderboard_opt_in = false, opted_in_at = null
    where subject = 'subject-a'
  `)
  assert.deepEqual(await rank(db, 'subject-a', current), {
    ranked: false, rank: null, display_alias: 'Alpha', reason: 'not_opted_in', total_participants: 1,
  })
  assert.deepEqual(await leaderboard(db, current, 50, 0), {
    entries: [{ rank: 1, display_alias: 'Beta', ...alphaRecords }],
    total_eligible: 1,
  })
  assert.deepEqual(await records(db, 'subject-a', current), alphaRecords)
})
