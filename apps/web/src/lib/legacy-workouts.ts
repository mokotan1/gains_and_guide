import names from '../../scripts/exercise_name_ko.json';
import type { Transfer } from './records';
import { validSet, type Movement, type Session } from './workout';

const displayNames = new Map(Object.entries(names));
const exerciseIds = new Map([...displayNames].map(([id, name]) => [name, id]));
const display = (name: string) => displayNames.get(name.trim()) ?? name.trim();
const signature = (date: string, name: string, kg: number, reps: number) =>
  JSON.stringify([date, display(name), kg, reps]);

function parse(value: unknown) {
  if (!value || typeof value !== 'object') return;
  const { date, name, sets, weight, reps, client_row_key, id } = value as Record<string, unknown>;
  const key = client_row_key ?? id;
  if (typeof key !== 'string' || !key.trim() || typeof name !== 'string' || !name.trim() ||
      typeof date !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(date) ||
      date < '1900-01-01' || date > '2200-12-31' || !Number.isFinite(Date.parse(date)) ||
      new Date(date).toISOString().slice(0, 10) !== date ||
      typeof weight !== 'number' || typeof reps !== 'number') return;
  const set = { key: 'legacy-set:' + key, kg: String(weight), reps: String(reps), done: true };
  if (!validSet(set)) return;
  const order = typeof sets === 'number' && Number.isInteger(sets) && sets > 0 ? sets : Infinity;
  return { date, name: display(name), order, set, match: signature(date, name, weight, reps) };
}

// Android stored one row per set, without a session ID. Keep the original
// calendar day authoritative and never turn these projections into uploads.
export function legacyWorkouts(legacy: unknown[], current: Transfer[]): Session[] {
  const counts = new Map<string, number>();
  const ids = new Map<string, string>();
  for (const row of current) {
    if (row.kind !== 'workout') continue;
    for (const set of row.data.sets) {
      const key = signature(row.date, set.name, set.kg, set.reps);
      counts.set(key, (counts.get(key) ?? 0) + 1);
      ids.set(display(set.name), set.exercise_id);
    }
  }
  const days = new Map<string, Map<string, Movement>>();
  const seen = new Set<string>();
  const rows = legacy.map(parse).filter(row => row !== undefined);
  rows.sort((a, b) => b.date.localeCompare(a.date) || a.order - b.order ||
    a.set.key.localeCompare(b.set.key));
  for (const { date, name, set, match } of rows) {
    if (seen.has(set.key)) continue;
    seen.add(set.key);
    const remaining = counts.get(match) ?? 0;
    if (remaining > 0) {
      counts.set(match, remaining - 1);
      continue;
    }
    const movements = days.get(date) ?? new Map<string, Movement>();
    days.set(date, movements);
    const id = ids.get(name) ?? exerciseIds.get(name) ?? name;
    const movement: Movement = movements.get(name) ?? { id, key: 'legacy:' + date + ':' + name, name, sets: [] };
    movement.sets.push(set);
    movements.set(name, movement);
  }
  return Array.from(days, ([date, movements]) => ({
    id: 'legacy-day:' + date, localDate: date, date: date + 'T12:00:00.000Z',
    movements: [...movements.values()],
  }));
}
