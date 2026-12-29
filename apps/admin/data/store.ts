import { randomUUID } from 'node:crypto';
import { PGlite, type Transaction } from '@electric-sql/pglite';
import type { Action, AdminStore, Dashboard, Member, Notice, Ticket } from '../contract.ts';
import { schema } from './schema.ts';
import { seed } from './seed.ts';

const calendar = `with clock as (
  select $1::timestamptz as now_at, ($1::timestamptz at time zone 'Asia/Seoul')::date as today
)`;

export class AdminActionError extends Error {
  constructor(public readonly status: 404 | 409, message: string) {
    super(message);
    this.name = 'AdminActionError';
  }
}

async function readDashboard(db: Transaction, now: string): Promise<Dashboard> {
  const { rows: [users] } = await db.query<Omit<Dashboard['users'], 'providers'> & { date: string }>(`${calendar}
    select today::text as date, count(a.id)::int as total,
      count(*) filter (where joined_at >= (today::timestamp at time zone 'Asia/Seoul'))::int as today,
      count(*) filter (where joined_at >= date_trunc('week', clock.today::timestamp) at time zone 'Asia/Seoul')::int as week,
      count(a.id) filter (where not exists (
        select 1 from admin_record_events e where e.user_id = a.id and e.created_at <= now_at
      ))::int as inactive
    from clock left join admin_accounts a on a.joined_at <= now_at
    group by clock.today`, [now]);

  const { rows: providers } = await db.query<Dashboard['users']['providers'][number]>(`
    select provider as name, count(*)::int as count from admin_accounts
    where joined_at <= $1::timestamptz group by provider order by count desc, provider`, [now]);

  const { rows: activity } = await db.query<Dashboard['activity'][number]>(`${calendar}
    select (today - offset_days)::text as date, count(distinct user_id)::int as dau,
      count(*) filter (where kind = 'food')::int as meals,
      count(*) filter (where kind = 'workout')::int as workouts
    from clock cross join generate_series(0, 6) as offset_days
    left join admin_record_events e on e.created_at <= now_at
      and e.created_at >= ((today - offset_days)::timestamp at time zone 'Asia/Seoul')
      and e.created_at < ((today - offset_days + 1)::timestamp at time zone 'Asia/Seoul')
    group by today, offset_days order by offset_days desc`, [now]);

  const { rows: retention } = await db.query<{ day: number; eligible: number; returned: number }>(`${calendar},
    cohorts as (
      select id, day, (joined_at at time zone 'Asia/Seoul')::date + day as return_day
      from clock cross join (values (1), (7)) as days(day)
      left join admin_accounts on (joined_at at time zone 'Asia/Seoul')::date + day < today
    )
    select day, count(id)::int as eligible, count(*) filter (where exists (
      select 1 from admin_record_events e where e.user_id = cohorts.id
        and e.created_at >= (return_day::timestamp at time zone 'Asia/Seoul')
        and e.created_at < ((return_day + 1)::timestamp at time zone 'Asia/Seoul')
    ))::int as returned from cohorts group by day order by day`, [now]);

  const recent = `created_at > $1::timestamptz - interval '24 hours' and created_at <= $1::timestamptz`;
  const { rows: misses } = await db.query<Dashboard['misses'][number]>(`
    select kind as type, value as query, count(*)::int as count from admin_food_misses
    where ${recent} group by kind, value order by count desc, kind, value`, [now]);

  const { rows: [api] } = await db.query<Omit<Dashboard['api'], 'errors'>>(`
    select count(*)::int as requests, count(*) filter (where status >= 400)::int as failures
    from admin_api_events where ${recent}`, [now]);
  const { rows: errors } = await db.query<Dashboard['api']['errors'][number]>(`
    select created_at as at, route as endpoint, status from admin_api_events
    where ${recent} and status >= 500 order by created_at desc, id desc`, [now]);

  const { rows: members } = await db.query<Member>(`
    select a.id, alias, provider, joined_at as "joinedAt", last_seen_at as "lastSeenAt", status,
      count(*) filter (where kind = 'food')::int as meals,
      count(*) filter (where kind = 'workout')::int as workouts
    from admin_accounts a left join admin_record_events e on a.id = e.user_id and e.created_at <= $1::timestamptz
    where a.joined_at <= $1::timestamptz group by a.id order by joined_at desc, a.id`, [now]);

  const { rows: tickets } = await db.query<Ticket>(`
    select id, kind as type, user_id as "memberId", message, created_at as "createdAt",
      case when status = 'pending' then 'open' else 'resolved' end as status
    from admin_requests order by (status = 'pending') desc, created_at desc, id`);

  const { rows: notices } = await db.query<Notice>(`
    select id, title, body, status = 'published' as published, updated_at as "updatedAt"
    from admin_announcements order by updated_at desc, id`);

  const { rows: audit } = await db.query<Dashboard['audit'][number]>(`
    select created_at as at, actor, action, target_id as target from admin_audit order by created_at desc, id desc`);

  const { date, ...userCounts } = users;
  return {
    today: date,
    users: { ...userCounts, providers },
    activity,
    retention: { d1: { eligible: retention[0].eligible, returned: retention[0].returned },
      d7: { eligible: retention[1].eligible, returned: retention[1].returned } },
    misses,
    api: { ...api, errors: errors.map(error => ({ ...error, at: new Date(error.at).toISOString() })) },
    members: members.map(member => ({ ...member, joinedAt: new Date(member.joinedAt).toISOString(),
      lastSeenAt: member.lastSeenAt === null ? null : new Date(member.lastSeenAt).toISOString() })),
    tickets: tickets.map(ticket => ({ ...ticket, createdAt: new Date(ticket.createdAt).toISOString() })),
    notices: notices.map(notice => ({ ...notice, updatedAt: new Date(notice.updatedAt).toISOString() })),
    audit: audit.map(entry => ({ ...entry, at: new Date(entry.at).toISOString() })),
  };
}

async function executeAction(db: Transaction, action: Action, actor: string, now: string): Promise<void> {
  let id: string;
  if (action.kind === 'notice') {
    const status = action.published ? 'published' : 'draft';
    id = action.id ?? randomUUID();
    if (action.id === undefined) {
      await db.query(`insert into admin_announcements (id, title, body, status, created_at, updated_at)
        values ($1, $2, $3, $4, $5, $5)`, [id, action.title, action.body, status, now]);
    } else {
      const { affectedRows } = await db.query(`update admin_announcements
        set title = $2, body = $3, status = $4, updated_at = $5 where id = $1`,
      [id, action.title, action.body, status, now]);
      if (!affectedRows) throw new AdminActionError(404, '공지를 찾을 수 없습니다.');
    }
  } else if (action.kind === 'resolve') {
    id = action.id;
    const { rows: [ticket] } = await db.query<{ kind: Ticket['type']; status: string }>(
      `select kind, status from admin_requests where id = $1 for update`, [id]);
    if (!ticket) throw new AdminActionError(404, '요청을 찾을 수 없습니다.');
    if (ticket.kind !== 'feedback') throw new AdminActionError(409, '계정을 삭제해야 삭제 요청이 완료됩니다.');
    if (ticket.status === 'resolved') return;
    await db.query(`update admin_requests set status = 'resolved', resolved_at = $2 where id = $1`, [id, now]);
  } else {
    id = action.id;
    const { rows: [member] } = await db.query<{ status: Member['status'] }>(
      `select status from admin_accounts where id = $1 for update`, [id]);
    if (!member) throw new AdminActionError(404, '사용자를 찾을 수 없습니다.');
    const status = { suspend: 'suspended', restore: 'active', delete: 'deleted' }[action.kind];
    if (member.status === status) return;
    if (member.status === 'deleted') throw new AdminActionError(409, '삭제 처리된 계정의 상태는 변경할 수 없습니다.');
    await db.query(`update admin_accounts set status = $2 where id = $1`, [id, status]);
    if (action.kind === 'delete') {
      await db.query(`update admin_requests set status = 'resolved', resolved_at = $2
        where user_id = $1 and kind = 'deletion' and status = 'pending'`, [id, now]);
    }
  }
  await db.query(`insert into admin_audit (actor, action, target_id, created_at) values ($1, $2, $3, $4)`,
    [actor, action.kind, id, now]);
}

export async function createDemoStore(clock: () => Date = () => new Date()): Promise<AdminStore & { close(): Promise<void> }> {
  const db = new PGlite();
  try {
    await db.exec(schema);
    await db.transaction(async tx => {
      await tx.exec(`create temporary table demo_clock (now_at timestamptz not null, kst_day date not null) on commit drop`);
      await tx.query(`insert into demo_clock values ($1::timestamptz, ($1::timestamptz at time zone 'Asia/Seoul')::date)`,
        [clock().toISOString()]);
      await tx.exec(seed);
    });
  } catch (error) {
    await db.close();
    throw error;
  }
  return {
    dashboard: () => db.transaction(tx => readDashboard(tx, clock().toISOString())),
    execute: (action, actor) => db.transaction(tx => executeAction(tx, action, actor, clock().toISOString())),
    close: () => db.close(),
  };
}
