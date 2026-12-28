import { recordsDatabaseName } from './records-target';
import Dexie, { liveQuery, type Table } from 'dexie';
import { useEffect, useState } from 'react';
import {
  type Activity,
  type Body,
  type Entry,
  type Food,
  type Settings,
  defaults,
  shiftDay,
  validFood,
} from './nutrition';

type Day = { date: string; activity: Activity; complete?: boolean; version: number };
export type Preferences = { settings: Settings; version: number };
type Measurement = Body & { version: number };
const conflict = '다른 탭에서 기록이 바뀌었어요. 창을 닫고 최신 내용을 확인해 주세요.';
export const storageError =
  '저장소를 사용할 수 없어요. 브라우저의 저장 권한과 남은 공간을 확인해 주세요.';
export function explain(e: unknown) {
  return e instanceof Error && e.message === conflict ? conflict : storageError;
}

class Diary extends Dexie {
  entries!: Table<Entry, string>;
  favorites!: Table<Food, string>;
  products!: Table<Food, string>;
  bodies!: Table<Measurement, string>;
  days!: Table<Day, string>;
  prefs!: Table<Preferences, string>;
  constructor() {
    super(recordsDatabaseName('gains-guide-diary-v1'));
    this.version(1).stores({
      entries: 'id,date,created',
      favorites: 'id',
      products: '',
      bodies: 'date',
      days: 'date',
      prefs: '',
    });
  }
}
let instance: Diary;
function db() {
  return (instance ??= new Diary());
}
async function snapshot(date: string) {
  const d = db();
  return d.transaction('r', d.tables, async () => {
    const entries = await d.entries
      .where('date')
      .between(shiftDay(date, -6), date, true, true)
      .sortBy('created');
    const recent = await d.entries.orderBy('created').reverse().limit(100).toArray();
    const bodies = await d.bodies.where('date').belowOrEqual(date).reverse().toArray();
    const days = await d.days.where('date').between(shiftDay(date, -6), date, true, true).toArray();
    const day: Day = days.find((x) => x.date === date) ?? { date, activity: {}, version: 0 };
    const prefs = (await d.prefs.get('target')) ?? { settings: defaults, version: 0 };
    const favorites = await d.favorites.toArray();
    const foods = new Map<string, Food>();
    for (const { food } of recent) if (!foods.has(food.id)) foods.set(food.id, food);
    return { date, entries, days, day, prefs, bodies, favorites, recent: [...foods.values()] };
  });
}
export type DiaryData = Awaited<ReturnType<typeof snapshot>>;
export function useDiary(date: string) {
  const [data, set] = useState<DiaryData>();
  const [failed, setFailed] = useState(false);
  useEffect(() => {
    const sub = liveQuery(() => snapshot(date)).subscribe({
      next: (s) => {
        set(s);
        setFailed(false);
      },
      error: () => setFailed(true),
    });
    return () => sub.unsubscribe();
  }, [date]);
  return { data: data?.date === date ? data : undefined, failed };
}
function ensure(actual: { version: number } | undefined, expected: number) {
  if ((actual?.version ?? 0) !== expected) throw Error(conflict);
}
export async function saveEntry(entry: Omit<Entry, 'created'>, remove = false) {
  if (!remove && !validFood(entry.food, entry.quantity)) throw RangeError('Invalid portion');
  const d = db();
  await d.transaction('rw', [d.entries, d.days, d.products], async () => {
    const previous = await d.entries.get(entry.id);
    ensure(previous, entry.version);
    if (previous && previous.date !== entry.date) throw Error(conflict);
    if (remove) await d.entries.delete(entry.id);
    else {
      await d.entries.put({
        ...entry,
        created: previous?.created ?? Date.now(),
        version: entry.version + 1,
      });
      if (entry.food.barcode) await d.products.put(entry.food, entry.food.barcode.padStart(14, '0'));
    }
    const day = await d.days.get(entry.date);
    await d.days.put({
      date: entry.date,
      activity: day?.activity ?? {},
      version: (day?.version ?? 0) + 1,
    });
  });
}
export async function saveDay(day: Day) {
  const d = db();
  await d.transaction('rw', d.days, async () => {
    ensure(await d.days.get(day.date), day.version);
    await d.days.put({ ...day, version: day.version + 1 });
  });
}
export async function saveSettings(prefs: Preferences, body?: Measurement) {
  const d = db();
  await d.transaction('rw', [d.prefs, d.bodies], async () => {
    ensure(await d.prefs.get('target'), prefs.version);
    if (body) {
      ensure(await d.bodies.get(body.date), body.version);
      await d.bodies.put({ ...body, version: body.version + 1 });
    }
    await d.prefs.put({ ...prefs, version: prefs.version + 1 }, 'target');
  });
}
export async function favorite(food: Food, add: boolean) {
  if (add) await db().favorites.put(food);
  else await db().favorites.delete(food.id);
}
export function product(code: string) {
  return db().products.get(code.padStart(14, '0'));
}
