import { expect, it } from 'vitest';
import type { DiaryData } from './diary';
import { compareRecords, localRecords, toSession, type Transfer } from './records';
import { replaceDay, withAccountDiary, withAccountWorkouts } from './records-sync';

const date = '2026-12-30';
const device: DiaryData = {
  date, recent: [], days: [], bodies: [], favorites: [],
  day: { date, activity: {}, version: 0 },
  prefs: { settings: { mode: 'fixed', fixed: 1600, factor: 1.3, deficit: 300 }, version: 12 },
  entries: [{
    date, id: 'meal', version: 3, created: 123, meal: 'lunch', quantity: 1,
    food: { id: 'food', name: '예시', source: '직접 입력', basis: 1, unit: '회', kcal: 320, nutrients: {} },
  }],
};
const goal: Transfer = {
  kind: 'goal', date: '1970-01-01', id: 'goal', version: 2,
  data: { ...device.prefs.settings, fixed: 2100 },
};
const meal: Transfer = {
  kind: 'food', date, id: 'meal', version: 1,
  data: { food: device.entries[0].food, quantity: 2, meal: 'lunch' },
};
const workout: Transfer = {
  kind: 'workout', id: 'lift', date, version: 1,
  data: { started_at: date + 'T04:00:00Z', sets: [
    { id: 'set', name: '예시 운동', exercise_id: 'example', kg: 40, reps: 10 },
  ] },
};

it('계정 목표와 식사를 우선 표시하면서 기기 수정 버전과 비교용 원본을 유지한다', () => {
  const rows = [goal, meal];
  const view = withAccountDiary(device, rows);
  expect(view.prefs).toEqual({ settings: goal.data, version: 12 });
  expect(view.entries).toHaveLength(1);
  expect(view.entries[0]).toMatchObject({ quantity: 2, version: -1 });
  expect(compareRecords(localRecords(device, []), rows, date).map(r => r.state))
    .toEqual(['conflict', 'conflict']);
  expect(withAccountDiary(device, [])).toEqual(device);
  expect(device.prefs.settings.fixed).toBe(1600);
  expect(device.entries[0].quantity).toBe(1);
});

it('동일한 식사는 계속 수정할 수 있고 기간 밖의 계정 식사는 추가하지 않는다', () => {
  const view = withAccountDiary(device, [
    { ...meal, data: { ...meal.data, quantity: 1 } },
    { ...meal, id: 'old', date: '2026-12-23' },
    { ...meal, id: 'later', date: '2026-12-31' },
  ]);
  expect(view.entries).toHaveLength(1);
  expect(view.entries[0]).toBe(device.entries[0]);
});

it('같은 운동 ID는 계정 기준으로 한 번만 합산하고 일치하는 기기 사본은 재사용한다', () => {
  const local = toSession(workout);
  const other = { ...local, id: 'device-only' };
  expect(withAccountWorkouts([local], [workout])[0]).toBe(local);
  local.movements[0].sets[0].kg = '15';
  const view = withAccountWorkouts([local, other], [workout]);
  expect(view).toHaveLength(2);
  expect(view).toContain(other);
  expect(view.find(s => s.id === local.id)?.movements[0].sets[0].kg).toBe('40');
  expect(withAccountWorkouts([local], [])[0].movements[0].sets[0].kg).toBe('15');
});

it('날짜 조회 시 삭제한 목표는 제거하고 재생성된 낮은 버전도 반영한다', () => {
  const past = { ...meal, id: 'past', date: '2026-12-29' };
  expect(replaceDay([goal, meal, past], [], date)).toEqual([past]);
  const fresh = { ...goal, version: 1 };
  expect(replaceDay([goal, past], [fresh], date)).toEqual([past, fresh]);
});
