import type { DiaryData } from './diary';
import { bmr, shiftDay, type Activity, type Body } from './nutrition';

export type HealthRow = {
  kind: 'body' | 'activity' | 'cardio';
  date: string;
  id: string;
  version: number;
  data: Record<string, unknown>;
};

function record(value: unknown): value is Record<string, unknown> {
  return !!value && typeof value === 'object' && !Array.isArray(value);
}

function validDate(value: unknown): value is string {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const parsed = new Date(value + 'T00:00:00Z');
  return Number.isFinite(parsed.getTime()) && parsed.toISOString().slice(0, 10) === value;
}

function numeric(value: unknown, min: number, max: number) {
  return typeof value === 'number' && Number.isFinite(value) && value >= min && value <= max;
}

function validBody(d: Record<string, unknown>, date: string): d is Omit<Body, 'date'> {
  if (!Object.keys(d).every(k => ['kind','weight','muscle','height','age','sex','value'].includes(k)))
    return false;
  if (d.sex !== undefined && d.sex !== 'male' && d.sex !== 'female') return false;
  if (d.height !== undefined && !numeric(d.height, 0.01, 300)) return false;
  if (d.age !== undefined && (!numeric(d.age, 19, 150) || !Number.isInteger(d.age))) return false;
  if (d.value !== undefined && !numeric(d.value, 0.01, 1000000)) return false;
  if ([d.weight, d.muscle].some(v => v !== undefined && !numeric(v, 0.01, 1000))) return false;
  if (d.kind === 'weightOnly')
    return (d.weight !== undefined || d.muscle !== undefined) &&
      !(typeof d.weight === 'number' && typeof d.muscle === 'number' && d.muscle > d.weight);
  return bmr({ ...d, date } as Body) !== undefined;
}

const limits: Record<keyof Activity, number> = {
  steps: 2147483647, life: 1000000, exercise: 1000000, sleep: 1440, water: 100000,
  caffeine: 100000, alcohol: 10000, fatigue: 10, soreness: 10, fastingWeight: 1000,
};

function validActivity(d: Record<string, unknown>): d is Activity {
  return Object.entries(d).every(([key, v]) =>
    Object.hasOwn(limits, key) && numeric(v, 0, limits[key as keyof Activity]) &&
    (key !== 'fastingWeight' || v !== 0) &&
    (!['steps', 'sleep', 'water', 'fatigue', 'soreness'].includes(key) || Number.isInteger(v)));
}

function validCardio(d: Record<string, unknown>) {
  return Object.keys(d).every(k => ['activity','course','minutes','distance','heartRate','rpe'].includes(k)) &&
    typeof d.activity === 'string' && !!d.activity.trim() && d.activity.length <= 60 &&
    (d.course === undefined || (typeof d.course === 'string' && d.course.length <= 100)) &&
    (d.minutes !== undefined || d.distance !== undefined) &&
    (d.minutes === undefined || numeric(d.minutes, 0.01, 1440)) &&
    (d.distance === undefined || numeric(d.distance, 0.001, 2000)) &&
    (d.heartRate === undefined || numeric(d.heartRate, 1, 300)) &&
    (d.rpe === undefined || numeric(d.rpe, 1, 10));
}

export function healthRows(value: unknown): HealthRow[] {
  if (!Array.isArray(value)) return [];
  const rows = new Map<string, HealthRow>();
  for (const row of value) {
    if (!record(row)) continue;
    const { kind, date, id, version, data } = row;
    if (!validDate(date) || typeof id !== 'string' || !id.trim() || !record(data) ||
        typeof version !== 'number' || !Number.isSafeInteger(version) || version < 1) continue;
    if (kind === 'body') {
      if (id !== date || !validBody(data, date)) continue;
    } else if (kind === 'activity') {
      if (id !== date || !validActivity(data)) continue;
    } else if (kind !== 'cardio' || !validCardio(data)) continue;
    const key = kind + ':' + id;
    if ((rows.get(key)?.version ?? 0) < version)
      rows.set(key, { kind, date, id, version, data: { ...data } });
  }
  return [...rows.values()];
}

// Keep device revisions for conflict checks. Account revisions belong only to the feed.
export function healthView(data: DiaryData, health: HealthRow[]): DiaryData {
  if (!health.length) return data;
  const bodies = new Map(data.bodies.map(b => [b.date, b]));
  const days = new Map(data.days.map(d => [d.date, d]));
  const start = shiftDay(data.date, -6);
  for (const { kind, date, data: fields } of health) {
    if (date > data.date) continue;
    if (kind === 'body' && validBody(fields, date)) {
      bodies.set(date, { ...fields, date, version: bodies.get(date)?.version ?? 0 });
    } else if (kind === 'activity' && date >= start && validActivity(fields)) {
      const day = date === data.date ? data.day : days.get(date) ?? { date, version: 0 };
      days.set(date, { ...day, activity: { ...fields } });
    }
  }
  return {
    ...data,
    bodies: [...bodies.values()].sort((a, b) => b.date.localeCompare(a.date)),
    days: [...days.values()].sort((a, b) => a.date.localeCompare(b.date)),
    day: days.get(data.date) ?? data.day,
  };
}
