import { liftColumns, profileColumns } from './columns.js';
import { ApiError, type Database, type Profile, type ProfileUpdate, type Lift, type LiftInput } from './contract.js';

const MAX_WEIGHT_KG = { squat: 400, bench: 300, deadlift: 400 };
const MAX_DAILY_SUBMISSIONS = 3;
const MAX_WEEKLY_IMPROVEMENT_RATIO = 1.1;

async function defaultAlias(subject: string): Promise<string> {
  const bytes = new TextEncoder().encode(`gains-big3:${subject}`);
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', bytes));
  const suffix = Array.from(digest.slice(0, 2), byte => byte.toString(16).padStart(2, '0')).join('');
  return `리프터-${suffix.toUpperCase()}`;
}

function normalizeAlias(raw: string): string {
  // Match Python str.strip(), including U+0085 and the four ASCII separators.
  const alias = raw.replace(/^[\p{White_Space}\u001c-\u001f]+|[\p{White_Space}\u001c-\u001f]+$/gu, '');
  if (!alias) return alias;

  const length = [...alias].length;
  if (length < 2 || length > 24) {
    throw new ApiError(400, 'display_alias must be 2..24 characters');
  }
  if (/[^가-힣A-Za-z0-9_-]/u.test(alias)) {
    throw new ApiError(400, 'display_alias may only contain Korean, letters, digits, _ or -');
  }
  return alias;
}

function isDuplicateAlias(error: unknown): boolean {
  if (typeof error !== 'object' || error === null || !('code' in error) || error.code !== '23505') {
    return false;
  }
  const aliasIndex = 'idx_strength_profiles_display_alias_lower';
  return ('constraint' in error && error.constraint === aliasIndex)
    || ('constraint_name' in error && error.constraint_name === aliasIndex);
}

export async function updateProfile(db: Database, subject: string, update: ProfileUpdate): Promise<Profile> {
  const requestedAlias = update.display_alias == null ? undefined : normalizeAlias(update.display_alias);

  try {
    return await db.transaction(async tx => {
      // Lock the parent even when the strength profile has yet to be created.
      await tx.query(`
        insert into public.user_profiles (subject, updated_at)
        values ($1, now())
        on conflict (subject) do update set updated_at = excluded.updated_at
      `, [subject]);

      const [existing] = await tx.query<Profile>(`
        select ${profileColumns}
        from public.strength_profiles
        where subject = $1
        for update
      `, [subject]);

      const alias = (requestedAlias ?? existing?.display_alias) || await defaultAlias(subject);
      const optedIn = update.competition_opted_in ?? existing?.competition_opted_in ?? false;
      const isOptingOut = update.competition_opted_in === false && update.leaderboard_opt_in === false;
      if (update.leaderboard_opt_in != null && !optedIn && !isOptingOut) {
        throw new ApiError(400, 'leaderboard visibility requires competition opt-in');
      }
      const leaderboard = optedIn && (update.leaderboard_opt_in ?? existing?.leaderboard_opt_in ?? true);
      const bodyWeight = update.body_weight_kg ?? existing?.body_weight_kg ?? null;
      if (bodyWeight != null && !(bodyWeight >= 30 && bodyWeight <= 250)) {
        throw new ApiError(400, 'body_weight_kg must be between 30 and 250');
      }

      const [profile] = await tx.query<Profile>(`
        insert into public.strength_profiles (
          subject, display_alias, competition_opted_in, leaderboard_opt_in, opted_in_at, body_weight_kg, updated_at
        )
        values ($1, $2, $3, $4, case when $3 then now() end, $5, now())
        on conflict (subject) do update set
          display_alias = excluded.display_alias,
          competition_opted_in = excluded.competition_opted_in,
          leaderboard_opt_in = excluded.leaderboard_opt_in,
          opted_in_at = case when excluded.competition_opted_in
            then coalesce(strength_profiles.opted_in_at, excluded.opted_in_at) end,
          body_weight_kg = excluded.body_weight_kg,
          updated_at = excluded.updated_at
        returning ${profileColumns}
      `, [subject, alias, optedIn, leaderboard, bodyWeight]);
      return profile!;
    });
  } catch (error) {
    if (isDuplicateAlias(error)) throw new ApiError(409, 'display_alias already taken');
    throw error;
  }
}

function estimateOneRepMax(weightKg: number, reps: number): number {
  const estimated = weightKg * (1 + reps / 30);
  // Python rounds exact half-cent ties to even. The ties that round down
  // occur at binary-exact values 0.125, 0.625, 1.125, and so on.
  if (estimated % 0.5 === 0.125) return Math.floor(estimated * 100) / 100;
  return Number(estimated.toFixed(2));
}

export function validateLiftScoring(input: LiftInput) {
  const cap = MAX_WEIGHT_KG[input.lift_type];
  if (input.weight_kg > cap) {
    throw new ApiError(400, `weight_kg exceeds plausible cap (${cap.toFixed(1)} kg)`);
  }
  if (input.reps > 12) throw new ApiError(400, 'reps above 12 are not accepted for competition scoring');
}

export async function submitLift(db: Database, subject: string, seasonId: string, input: LiftInput): Promise<Lift> {
  validateLiftScoring(input);
  const estimated = estimateOneRepMax(input.weight_kg, input.reps);

  return db.transaction(async tx => {
    const [profile] = await tx.query<{ competition_opted_in: boolean }>(`
      select competition_opted_in from public.strength_profiles
      where subject = $1
      for update
    `, [subject]);
    if (!profile?.competition_opted_in) {
      throw new ApiError(400, 'opt-in required before submitting lifts');
    }

    const [limits] = await tx.query<{ count_today: number; recent_best: number | null }>(`
      select count(*) filter (where submitted_at >= date_trunc('day', now()))::integer as count_today,
             max(estimated_1rm_kg) filter (
               where verification_status in ('self_reported', 'verified')
             )::double precision as recent_best
      from public.strength_lift_entries
      where subject = $1 and season_id = $2 and lift_type = $3
        and submitted_at >= now() - interval '168 hours'
    `, [subject, seasonId, input.lift_type]);
    if (limits!.count_today >= MAX_DAILY_SUBMISSIONS) {
      throw new ApiError(400, `maximum ${MAX_DAILY_SUBMISSIONS} submissions per lift per day`);
    }
    const recentBest = limits!.recent_best;
    if (recentBest != null && estimated > recentBest * MAX_WEEKLY_IMPROVEMENT_RATIO) {
      throw new ApiError(400,
        'estimated 1RM improvement exceeds safe weekly limit; verify weight and reps or wait before retrying');
    }

    const [lift] = await tx.query<Lift>(`
      insert into public.strength_lift_entries (
        subject, season_id, lift_type, weight_kg, reps, estimated_1rm_kg, source, verification_status, session_date
      )
      values ($1, $2, $3, $4, $5, $6, 'manual', 'self_reported', coalesce($7::date, (now() at time zone 'utc')::date))
      returning ${liftColumns}
    `, [subject, seasonId, input.lift_type, input.weight_kg, input.reps, estimated, input.session_date ?? null]);
    return lift!;
  });
}
