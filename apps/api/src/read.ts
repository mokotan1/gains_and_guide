import { liftColumns, profileColumns, timestamp } from './columns.js'
import type { Query, Profile, Season, Lift, Records, Rank, Board } from './contract.js'

const countableLifts = "verification_status in ('self_reported', 'verified')"
const bestLifts = `
  max(estimated_1rm_kg) filter (where lift_type = 'squat') as squat_1rm_kg,
  max(estimated_1rm_kg) filter (where lift_type = 'bench') as bench_1rm_kg,
  max(estimated_1rm_kg) filter (where lift_type = 'deadlift') as deadlift_1rm_kg
`
const rankedLifts = `
  with bests as (
    select e.subject, p.display_alias, ${bestLifts}
    from public.strength_lift_entries e
    join public.strength_profiles p on p.subject = e.subject
    where e.season_id = $1 and ${countableLifts}
      and p.competition_opted_in and p.leaderboard_opt_in
    group by e.subject, p.display_alias
  ), totals as (
    select *, squat_1rm_kg + bench_1rm_kg + deadlift_1rm_kg as total_1rm_kg
    from bests
    where squat_1rm_kg is not null and bench_1rm_kg is not null and deadlift_1rm_kg is not null
  ), ranked as (
    select *, rank() over (order by total_1rm_kg desc, display_alias asc)::int as rank
    from totals
  )
`

export async function season(db: Query, seasonId?: string): Promise<Season | null> {
  const [row] = await db.query<Season>(`
    select id, slug, name, is_active,
           ${timestamp('starts_at')},
           ${timestamp('ends_at')}
    from public.strength_seasons
    ${seasonId === undefined
      ? 'where is_active and starts_at <= now() and ends_at >= now() order by starts_at desc limit 1'
      : 'where id = $1'}
  `, seasonId === undefined ? [] : [seasonId])
  return row ?? null
}

export async function profile(db: Query, subject: string): Promise<Profile | null> {
  const [row] = await db.query<Profile>(`
    select ${profileColumns}
    from public.strength_profiles
    where subject = $1
  `, [subject])
  return row ?? null
}

export async function records(db: Query, subject: string, seasonId: string): Promise<Records> {
  const [row] = await db.query<Records>(`
    with bests as (
      select ${bestLifts}
      from public.strength_lift_entries
      where subject = $1 and season_id = $2 and ${countableLifts}
    )
    select squat_1rm_kg::float8, bench_1rm_kg::float8, deadlift_1rm_kg::float8,
           (squat_1rm_kg + bench_1rm_kg + deadlift_1rm_kg)::float8 as total_1rm_kg
    from bests
  `, [subject, seasonId])
  return row!
}

export async function recent(db: Query, subject: string, seasonId: string, limit: number): Promise<Lift[]> {
  limit = Math.max(0, Math.min(limit, 20))
  if (limit === 0) return []

  return db.query<Lift>(`
    select ${liftColumns}
    from public.strength_lift_entries e
    where subject = $1 and season_id = $2
    order by e.submitted_at desc
    limit $3
  `, [subject, seasonId, limit])
}

export async function rank(db: Query, subject: string, seasonId: string): Promise<Rank> {
  const [row] = await db.query<Rank>(`
    ${rankedLifts}
    select r.rank is not null as ranked, r.rank, p.display_alias,
           case
             when p.competition_opted_in is not true then 'not_opted_in'
             when not p.leaderboard_opt_in then 'leaderboard_hidden'
             when r.rank is null then 'incomplete_lifts'
           end as reason,
           c.total_participants
    from (select count(*)::int as total_participants from ranked) c
    left join public.strength_profiles p on p.subject = $2
    left join ranked r on r.subject = p.subject
  `, [seasonId, subject])
  return row!
}

export async function leaderboard(db: Query, seasonId: string, limit: number, offset: number): Promise<Board> {
  type Entry = Board['entries'][number]
  type PageRow = ({ rank: null } | Entry) & { total_eligible: number }

  const rows = await db.query<PageRow>(`
    ${rankedLifts}
    select p.*, c.total_eligible
    from (select count(*)::int as total_eligible from ranked) c
    left join (
      select rank, display_alias, squat_1rm_kg::float8, bench_1rm_kg::float8,
             deadlift_1rm_kg::float8, total_1rm_kg::float8
      from ranked
      order by rank
      limit $2 offset $3
    ) p on true
    order by p.rank
  `, [seasonId, Math.max(1, Math.min(limit, 100)), Math.max(0, offset)])

  const entries: Entry[] = []
  for (const { total_eligible: _, ...entry } of rows) {
    if (entry.rank !== null) entries.push(entry)
  }
  return { entries, total_eligible: rows[0]!.total_eligible }
}
