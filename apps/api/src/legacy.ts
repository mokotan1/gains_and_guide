import { Hono } from 'hono';
import { ApiError, type Lift, type Profile, type Query, type Records, type Season } from './contract.js';
import { integer, jsonBody, legacyAlias, legacyLiftFields, legacySessionDate, legacyVisibility, seasonId } from './input.js';
import { leaderboard, profile, records, season } from './read.js';
import type { Environment } from './competition-fixture.js';
import { submitLift, updateProfile, validateLiftScoring } from './write.js';

async function requireSeason(db: Query, id?: string) {
  const selected = await season(db, seasonId(id));
  if (!selected) throw new ApiError(404, 'Season not found');
  return selected;
}

function legacyStats(result: Records) {
  return {
    bests: { squat: result.squat_1rm_kg, bench: result.bench_1rm_kg, deadlift: result.deadlift_1rm_kg },
    total_1rm_kg: result.total_1rm_kg,
  };
}

function legacyTimestamp(value: string) {
  return value.replace(/(?:\.000000)?Z$/, '+00:00');
}

function legacySeason(value: Season | null) {
  return value && { ...value, starts_at: legacyTimestamp(value.starts_at), ends_at: legacyTimestamp(value.ends_at) };
}

function legacyProfile(value: Profile | null) {
  return value && { ...value, opted_in_at: value.opted_in_at && legacyTimestamp(value.opted_in_at) };
}

function legacySubmission(value: Lift) {
  return { ...value, submitted_at: legacyTimestamp(value.submitted_at) };
}

export function legacyRoutes() {
  const app = new Hono<Environment>();
  app.get('/seasons/current', async c => c.json({ season: legacySeason(await season(c.var.db)) }));
  app.get('/profile/me', async c => c.json({ profile: legacyProfile(await profile(c.var.db, c.var.subject)) }));
  app.post('/opt-in', async c => {
    const display_alias = legacyAlias(await jsonBody(c.req.raw));
    const result = await updateProfile(c.var.db, c.var.subject, {
      display_alias, competition_opted_in: true, leaderboard_opt_in: true,
    }).catch(error => {
      if (error instanceof ApiError) throw error;
      throw new ApiError(500, 'Failed to opt in');
    });
    return c.json({ profile: legacyProfile(result) });
  });
  app.post('/opt-out', async c => {
    const result = await updateProfile(c.var.db, c.var.subject, {
      competition_opted_in: false, leaderboard_opt_in: false,
    }).catch(() => {
      throw new ApiError(500, 'Failed to opt out');
    });
    return c.json({ profile: legacyProfile(result) });
  });
  app.post('/leaderboard-visibility', async c => {
    const visible = legacyVisibility(await jsonBody(c.req.raw));
    try {
      const result = await updateProfile(c.var.db, c.var.subject, { leaderboard_opt_in: visible });
      return c.json({ profile: legacyProfile(result) });
    } catch (error) {
      if (error instanceof ApiError && error.detail === 'leaderboard visibility requires competition opt-in') {
        throw new ApiError(400, 'competition opt-in required before changing leaderboard visibility');
      }
      throw new ApiError(500, 'Failed to update visibility');
    }
  });
  app.post('/submit', async c => {
    const { db, subject } = c.var;
    const { lift_type, weight_kg, reps, session_date } = legacyLiftFields(await jsonBody(c.req.raw));
    const active = await season(db);
    if (!active) throw new ApiError(404, 'No active competition season');
    if (lift_type !== 'squat' && lift_type !== 'bench' && lift_type !== 'deadlift') {
      throw new ApiError(400, "lift_type must be one of ('squat', 'bench', 'deadlift')");
    }
    const scoring = { lift_type, weight_kg, reps } as const;
    validateLiftScoring(scoring);
    const input = { ...scoring, session_date: legacySessionDate(session_date) };
    const submission = await submitLift(db, subject, active.id, input).catch(error => {
      if (error instanceof ApiError) throw error;
      throw new ApiError(500, 'Failed to submit lift');
    });
    const stats = legacyStats(await records(db, subject, active.id));
    return c.json({ submission: legacySubmission(submission), season: legacySeason(active), ...stats });
  });
  app.get('/me/stats', async c => {
    const { db, subject } = c.var;
    const selected = await requireSeason(db, c.req.query('season_id'));
    return c.json({
      season: legacySeason(selected), profile: legacyProfile(await profile(db, subject)),
      ...legacyStats(await records(db, subject, selected.id)),
    });
  });
  app.get('/leaderboard', async c => {
    const limit = integer(c.req.query('limit'), 'limit', 50, 1, 100);
    const offset = integer(c.req.query('offset'), 'offset', 0, 0);
    const { db } = c.var;
    const selected = await requireSeason(db, c.req.query('season_id'));
    const { entries } = await leaderboard(db, selected.id, limit, offset);
    return c.json({ season: legacySeason(selected), entries, limit, offset });
  });
  return app;
}
