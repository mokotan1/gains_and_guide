import { expect, test } from 'vitest';
import { legacyWorkouts } from './legacy-workouts';
import type { Transfer } from './records';
import { summary } from './workout';

const row = { client_row_key: 'a', date: '2024-02-29', name: 'Barbell Squat', sets: 1, weight: 30, reps: 5 };
const current: Transfer = {
  kind: 'workout', date: row.date, version: 1, id: 'current',
  data: { started_at: '2024-02-29T01:00:00Z', sets: [
    { id: 'one', exercise_id: 'squat', name: '백 스쿼트', kg: 30, reps: 5 },
    { id: 'two', exercise_id: 'squat', name: '백 스쿼트', kg: 30, reps: 5 },
  ] },
};

test('이전 운동은 날짜와 종목으로 묶고 각 행을 순번에 맞게 한 세트로 표시한다', () => {
  const rows = [
    { ...row, client_row_key: 'b', sets: 2, weight: 31.125 },
    { ...row, client_row_key: 'c', name: '풀업', weight: 0 },
    { ...row, client_row_key: 'd', date: '2024-02-28' },
    row, row,
  ];
  const result = legacyWorkouts(rows, []);
  expect(result).toEqual(legacyWorkouts([...rows].reverse(), []));
  expect(result.map(s => s.localDate)).toEqual(['2024-02-29', '2024-02-28']);
  expect(result[0].movements.map(m => m.name)).toEqual(['백 스쿼트', '풀업']);
  expect(result[0].movements[0].sets.map(s => s.kg)).toEqual(['30', '31.125']);
  expect(summary(result[0].movements)).toMatchObject({ count: 3, reps: 15, volume: 305.625 });
});

test('동일한 세트는 현재 기록에 있는 개수만 제외하고 다른 날짜와 횟수는 유지한다', () => {
  const result = legacyWorkouts([
    row, { ...row, client_row_key: 'b' }, { ...row, client_row_key: 'c' },
    { ...row, client_row_key: 'd', date: '2024-02-28' },
    { ...row, client_row_key: 'e', reps: 6 },
  ], [current]);
  expect(result[0].movements[0].id).toBe('squat');
  expect(result[0].movements[0].sets.map(s => s.reps)).toEqual(['5', '6']);
  expect(result[1].movements[0].sets).toHaveLength(1);
});

test('잘못된 행을 건너뛰고 다른 세트를 유지한다', () => {
  const result = legacyWorkouts([
    null, {}, { ...row, date: '2025-02-29' }, { ...row, date: '2025-13-01' },
    { ...row, weight: null }, { ...row, weight: -1 }, { ...row, reps: 0 },
    { ...row, reps: 2.5 }, { ...row, name: '  ' }, { ...row, client_row_key: '' }, row,
  ], []);
  expect(result).toEqual(legacyWorkouts([row], []));
});
