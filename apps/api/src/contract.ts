export interface Query {
  query<Row = Record<string, unknown>>(sql: string, params?: unknown[]): Promise<Row[]>;
}
export interface Database extends Query {
  transaction<T>(fn: (tx: Query) => Promise<T>): Promise<T>;
}

export class ApiError extends Error {
  constructor(readonly status: 400 | 401 | 403 | 404 | 409 | 422 | 500 | 503, readonly detail: string) {
    super(detail);
  }
}

export type Season = {
  id: string;
  slug: string;
  name: string;
  starts_at: string;
  ends_at: string;
  is_active: boolean;
};
export type Profile = {
  display_alias: string;
  competition_opted_in: boolean;
  leaderboard_opt_in: boolean;
  opted_in_at: string | null;
  body_weight_kg: number | null;
};
export type ProfileUpdate = {
  [K in Exclude<keyof Profile, 'opted_in_at'>]?: Profile[K] | null;
};
export type LiftInput = {
  lift_type: 'squat' | 'bench' | 'deadlift';
  weight_kg: number;
  reps: number;
  session_date?: string | null;
};
export type Lift = LiftInput & {
  id: string;
  estimated_1rm_kg: number;
  source: string;
  verification_status: string;
  session_date: string;
  submitted_at: string;
};
export type Records = {
  squat_1rm_kg: number | null;
  bench_1rm_kg: number | null;
  deadlift_1rm_kg: number | null;
  total_1rm_kg: number | null;
};
export type Rank = {
  ranked: boolean;
  rank: number | null;
  display_alias: string | null;
  reason: string | null;
  total_participants: number;
};
export type BoardEntry = { rank: number; display_alias: string } & {
  [K in keyof Records]: number;
};
export type Board = { entries: BoardEntry[]; total_eligible: number };
