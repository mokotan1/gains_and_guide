// Match FastAPI's UTC timestamps, including all six digits for fractional seconds.
// Only the fixed SQL identifiers below are allowed, never request parameters.
export function timestamp(column: 'opted_in_at' | 'submitted_at' | 'starts_at' | 'ends_at') {
  return `replace(to_char(${column} at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'), '.000000Z', 'Z') as ${column}`;
}

export const profileColumns = `
  display_alias, competition_opted_in, leaderboard_opt_in,
  ${timestamp('opted_in_at')}, body_weight_kg::float8 as body_weight_kg`;

export const liftColumns = `
  id, lift_type, weight_kg::float8, reps, estimated_1rm_kg::float8,
  source, verification_status, to_char(session_date, 'YYYY-MM-DD') as session_date,
  ${timestamp('submitted_at')}`;
