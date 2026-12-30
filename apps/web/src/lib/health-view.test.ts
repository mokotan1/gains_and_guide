import { expect, it } from 'vitest';
import type { DiaryData } from './diary';
import { healthRows, healthView, type HealthRow } from './health-view';
import { defaults, energy } from './nutrition';

const date = '2026-12-30';
const prior = '2026-12-29';
function row(kind: HealthRow['kind'], data: HealthRow['data'], day = date): HealthRow {
  return { kind, date: day, id: day, version: 17, data };
}

const day = { date, activity: { exercise: 900, steps: 100 }, complete: true, version: 3 };
const device: DiaryData = {
  date, day, days: [day], prefs: { settings: defaults, version: 2 },
  bodies: [{ date: prior, kind: 'weightOnly', weight: 80, version: 4 }],
  entries: [], favorites: [], recent: [],
};

it('projects account data for energy without copying revisions or mutating the device diary', () => {
  const original = structuredClone(device);
  const view = healthView(device, healthRows([
    row('body', { kind: 'measuredBmr', value: 1550, weight: 75 }, prior),
    row('body', { kind: 'measuredBmr', value: 1200 }, '2026-11-01'),
    row('body', { kind: 'weightOnly', weight: 85 }, '2026-12-31'),
    row('activity', { exercise: 0, life: 400, fastingWeight: 70 }),
    row('activity', { steps: 200 }, '2026-12-24'),
    row('activity', { steps: 300 }, '2026-12-23'),
    row('activity', { steps: 400 }, '2026-12-31'),
  ]));
  expect(view.bodies.map(b => [b.date, b.version])).toEqual([[prior, 4], ['2026-11-01', 0]]);
  expect(view.days.map(d => [d.date, d.version])).toEqual([['2026-12-24', 0], [date, 3]]);
  expect(view.day).toEqual({ ...day, activity: { exercise: 0, life: 400, fastingWeight: 70 } });
  expect(view.days[1]).toEqual(view.day);
  const a = view.day.activity;
  expect(energy(view.bodies[0], view.prefs.settings, a, 10, 100, date, new Date(date), a.fastingWeight))
    .toMatchObject({ resting: 1550, projected: 1950, target: 1650, left: 1550, protein: 112 });
  expect(device).toEqual(original);
  expect(healthView(device, [])).toBe(device);
});

it('rejects malformed rows without discarding other records and keeps the latest revision', () => {
  const activity = row('activity', { steps: 900 });
  const cardio = { ...row('cardio', { activity: '걷기', distance: 3 }), id: 'walk' };
  expect(healthRows(null)).toEqual([]);
  expect(healthRows([
    null, [], {}, activity, { ...activity, version: 3, data: { steps: 0 } }, cardio,
    { ...activity, id: 'other' }, { ...cardio, id: 'broken', version: 0 },
    row('activity', { steps: 3.5 }, prior), row('activity', { sleep: 1441 }, prior),
    row('activity', { exercise: Infinity }, prior), row('activity', { water: '5' }, prior),
    row('activity', { fastingWeight: 0 }, prior), row('activity', { version: 8 }, prior),
    row('body', { kind: 'weightOnly', weight: 60 }, '2026-02-29'),
    row('body', { kind: 'measuredBmr', value: -10 }),
    row('body', { kind: 'heightWeight', weight: 80, height: 180, sex: 'unknown', age: 30 }),
    row('body', { kind: 'weightOnly', weight: 70, muscle: 80 }),
    row('cardio', { activity: '걷기' }), row('cardio', { activity: '걷기', minutes: 20, rpe: 11 }),
  ])).toEqual([activity, cardio]);
});
