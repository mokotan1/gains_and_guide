import { account, guardRecordRequest } from './records-auth';
import { dayKey, meals, validFood, type Food, type Meal, type Settings } from './nutrition';
import { type DiaryData, saveEntry, saveSettings } from './diary';
import { type Session, validSet } from './workout';
import { importSession } from './store';

type SetRow = { id: string; exercise_id: string; name: string; kg: number; reps: number };
type Workout = { started_at: string; sets: SetRow[] };
type MealData = { meal: Meal; quantity: number; food: Food };
export type Transfer = { id: string; date: string; version: number } & (
  | { kind: 'goal'; data: Settings }
  | { kind: 'food'; data: MealData }
  | { kind: 'workout'; data: Workout }
);

export const recordKey = (r: Transfer) => r.kind + ':' + r.id;
export function localRecords(d: DiaryData, history: Session[]): Transfer[] {
  const rows: Transfer[] = [];
  if (d.prefs.version)
    rows.push({
      kind: 'goal',
      id: 'goal',
      date: '1970-01-01',
      version: d.prefs.version,
      data: d.prefs.settings,
    });
  for (const { id, meal, quantity, food, date, version } of d.entries) {
    if (date === d.date) rows.push({ kind: 'food', id, date, version, data: { meal, quantity, food } });
  }
  return rows.concat(workoutRecords(history, d.date));
}

export function workoutRecords(history: Session[], day?: string): Transfer[] {
  const rows: Transfer[] = [];
  for (const session of history) {
    const date = session.localDate ?? dayKey(new Date(session.date));
    if (day && date !== day) continue;
    const sets = session.movements.flatMap((m) =>
      m.sets
        .filter((s) => s.done && validSet(s))
        .map((s) => ({
          id: s.key,
          exercise_id: m.id,
          name: m.name,
          kg: Number(s.kg),
          reps: Number(s.reps),
        })),
    );
    if (sets.length)
      rows.push({
        id: session.id,
        kind: 'workout',
        date,
        version: 0,
        data: { started_at: session.date, sets },
      });
  }
  return rows;
}
function canonical(data: Transfer['data']) {
  return JSON.stringify(data, (_, value) =>
    value && typeof value === 'object' && !Array.isArray(value)
      ? Object.fromEntries(Object.entries(value).sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0)))
      : value,
  );
}
export function sameContent(a: Transfer, b: Transfer) {
  return recordKey(a) === recordKey(b) && a.date === b.date && canonical(a.data) === canonical(b.data);
}
export function compareRecords(local: Transfer[], accountRows: Transfer[], date: string) {
  const device = new Map(local.map(r => [recordKey(r), r]));
  const cloud = new Map(accountRows.filter(r => r.kind === 'goal' || r.date === date)
    .map(r => [recordKey(r), r]));
  return [...new Set([...device.keys(), ...cloud.keys()])].map(key => {
    const here = device.get(key), there = cloud.get(key);
    const kind = (here ?? there!).kind;
    const state = !here ? 'download' : !there ? 'upload' : sameContent(here, there) ? 'matched'
      : kind === 'workout' ? 'locked' : 'conflict';
    return { key, kind, here, there, state } as const;
  });
}
export type RecordPair = ReturnType<typeof compareRecords>[number];

export function describeRecord(r: Transfer) {
  if (r.kind === 'food')
    return meals[r.data.meal] + ' · ' + r.data.food.name + ' ' + r.data.quantity + r.data.food.unit;
  if (r.kind === 'workout') return r.data.sets[0].name + ' · ' + r.data.sets.length + '세트';
  const s = r.data;
  return s.mode === 'expenditureMinusDeficit'
    ? '목표 · 활동 계수 ' +
        s.factor +
        ' · 적자 ' +
        s.deficit +
        ' kcal' +
        (s.fixed ? ' · 대체 목표 ' + s.fixed + ' kcal' : '')
    : '고정 목표 · ' +
        (s.fixed ?? '미설정') +
        ' kcal' +
        (s.mode === 'fixedPlusExercise' ? ' + 운동' : '');
}
function text(v: unknown): v is string {
  return typeof v === 'string' && !!v.trim();
}
export function validRecord(row: Transfer, date: string) {
  if (!row || !text(row.id) || !Number.isInteger(row.version) || row.version < 1 || !row.data)
    return false;
  if (row.kind === 'goal') {
    const s = row.data;
    return (
      row.id === 'goal' &&
      row.date === '1970-01-01' &&
      ['fixed', 'fixedPlusExercise', 'expenditureMinusDeficit'].includes(s.mode) &&
      Number.isFinite(s.factor) &&
      s.factor >= 1 &&
      s.factor <= 1.6 &&
      Number.isInteger(s.deficit) &&
      s.deficit >= 0 &&
      s.deficit <= 1000 &&
      (s.fixed === undefined || (Number.isInteger(s.fixed) && s.fixed > 0 && s.fixed <= 1000000))
    );
  }
  if (row.date !== date) return false;
  if (row.kind === 'food') {
    const { meal, quantity, food } = row.data;
    return (
      Object.hasOwn(meals, meal) &&
      !!food &&
      text(food.name) &&
      text(food.id) &&
      text(food.source) &&
      typeof food.nutrients === 'object' &&
      !!food.nutrients &&
      validFood(food, quantity)
    );
  }
  if (row.kind !== 'workout') return false;
  const { sets, started_at } = row.data;
  return (
    text(started_at) &&
    started_at.endsWith('Z') &&
    Number.isFinite(Date.parse(started_at)) &&
    Array.isArray(sets) &&
    sets.length > 0 &&
    sets.length <= 500 &&
    sets.every(
      (s) =>
        s &&
        text(s.id) &&
        text(s.exercise_id) &&
        text(s.name) &&
        Number.isFinite(s.kg) &&
        Number.isInteger(s.reps) &&
        validSet({ kg: String(s.kg), reps: String(s.reps), done: true, key: s.id }),
    ) &&
    new Set(sets.map((s) => s.id)).size === sets.length
  );
}
export async function readAccount(date: string) {
  const check = guardRecordRequest();
  const { data, error, status } = await account()
    .rpc('read_records_v1', { p_input: { date } })
    .abortSignal(AbortSignal.timeout(18000));
  check(status);
  if (
    error ||
    !Array.isArray(data?.records) ||
    !data.records.every((r: Transfer) => validRecord(r, date))
  )
    throw Error('read');
  return data.records as Transfer[];
}
export async function sendRecord(row: Transfer, expected: number) {
  const { kind, id, date, data } = row;
  const check = guardRecordRequest();
  const { data: result, error, status } = await account()
    .rpc('save_record_v1', {
      p_input: {
        kind,
        id,
        date,
        data,
        request_id: crypto.randomUUID(),
        expected_version: expected,
      },
    })
    .abortSignal(AbortSignal.timeout(18000));
  check(status);
  if (error?.message === 'record_erased') throw Error('erased');
  if (error?.code === 'PT409') throw Error('conflict');
  if (error || result?.version !== expected + 1) throw Error('save');
}

export function toSession(row: Transfer & { kind: 'workout' }): Session {
  const movements: Session['movements'] = [];
  for (const s of row.data.sets) {
    let m = movements.at(-1);
    if (!m || m.id !== s.exercise_id || m.name !== s.name) {
      m = { key: crypto.randomUUID(), id: s.exercise_id, name: s.name, sets: [] };
      movements.push(m);
    }
    m.sets.push({ key: s.id, kg: String(s.kg), reps: String(s.reps), done: true });
  }
  return { id: row.id, localDate: row.date, date: row.data.started_at, movements };
}
export async function receiveRecord(row: Transfer, expected: number) {
  if (row.kind === 'goal') return saveSettings({ version: expected, settings: row.data });
  if (row.kind === 'food')
    return saveEntry({ id: row.id, date: row.date, version: expected, ...row.data });
  return importSession(toSession(row));
}
