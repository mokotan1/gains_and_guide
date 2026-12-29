import { describe, expect, it } from 'vitest';
import { compareRecords, localRecords, sameContent, toSession, validRecord, type Transfer } from './records';
import { type DiaryData } from './diary';

const date = '2026-12-24';
const day: DiaryData = {
  date,
  entries: [],
  days: [],
  day: { date, activity: { steps: 8600, sleep: 420 }, version: 1 },
  recent: [],
  favorites: [],
  bodies: [{ date, kind: 'weightOnly', weight: 80, version: 1 }],
  prefs: { settings: { mode: 'fixed', fixed: 1800, deficit: 300, factor: 1.3 }, version: 5 },
};
const set = { id: 'a', exercise_id: 'barbell', name: '중량 운동', kg: 0, reps: 12 };
const workout = {
  kind: 'workout' as const,
  id: 'session',
  date,
  version: 1,
  data: { started_at: '2026-12-23T15:02:12.000Z', sets: [set, { ...set, id: 'b', kg: 17.125 }] },
};

describe('앱·웹 기록 교환', () => {
  it('시간대와 관계없이 원래 날짜와 세트 순서 및 소수 중량을 유지한다', () => {
    const session = toSession(workout);
    expect(session.localDate).toBe(date);
    expect(session.movements[0].sets.map((s) => s.kg)).toEqual(['0', '17.125']);
    const rows = localRecords(day, [session]);
    expect(rows[1]).toEqual({ ...workout, version: 0 });
    expect(validRecord(workout, date)).toBe(true);
    expect(validRecord(workout, '2026-12-23')).toBe(false);
    expect(validRecord({ ...workout, data: { ...workout.data, sets: [set, set] } }, date)).toBe(false);
  });
  it('전역 목표에 체성분·건강 원본·로컬 소유자 정보를 포함하지 않는다', () => {
    const rows = localRecords(day, []);
    expect(rows).toEqual([
      { kind: 'goal', id: 'goal', date: '1970-01-01', version: 5, data: day.prefs.settings },
    ]);
    expect(validRecord(rows[0], date)).toBe(true);
  });
  it('식사 비교 시 단위, 양과 0을 보존하고 필드 순서·기기 버전 차이는 무시한다', () => {
    const meal: Transfer = {
      kind: 'food',
      date,
      id: 'abc',
      version: 2,
      data: {
        meal: 'lunch',
        quantity: 150,
        food: {
          id: 'test',
          name: '예시',
          unit: 'ml',
          basis: 100,
          kcal: 0,
          source: '직접 입력',
          nutrients: { na: 0 },
        },
      },
    };
    expect(validRecord(meal, date)).toBe(true);
    expect(
      sameContent(meal, {
        ...meal,
        version: 3,
        data: { quantity: 150, food: meal.data.food, meal: 'lunch' },
      }),
    ).toBe(true);
    expect(sameContent(meal, { ...meal, data: { ...meal.data, quantity: 151 } })).toBe(false);
    expect(validRecord({ ...meal, data: { ...meal.data, quantity: 0 } }, date)).toBe(false);
  });
});

it('동기화는 선택한 날짜와 전체 목표만 비교하고 충돌·다운로드를 일괄 전송에서 제외한다', () => {
  const device = localRecords(day, [toSession(workout)]);
  const other = { ...workout, id: 'other' };
  const past = { ...workout, id: 'past', date: '2026-12-23' };
  const goal = { kind: 'goal' as const, id: 'goal', date: '1970-01-01', version: 2,
    data: { ...day.prefs.settings, fixed: 1900 } };
  const states = (account: Transfer[]) => compareRecords(device, account, date).map(r => r.state);
  expect(states([other, past])).toEqual(['upload', 'upload', 'download']);
  expect(states([goal, workout])).toEqual(['conflict', 'matched']);
  expect(states([{ ...workout, data: { ...workout.data, sets: [set] } }])).toEqual(['upload', 'locked']);
});
