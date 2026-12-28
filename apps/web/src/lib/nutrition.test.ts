import { describe, expect, it } from 'vitest';
import {
  amount,
  bmr,
  checkLabel,
  defaults,
  energy,
  kcal,
  macroScore,
  shiftDay,
  strengthEstimate,
  targetDeficit,
  totals,
  validBarcode,
  validFood,
  type Body,
  type Entry,
  type Food,
} from './nutrition';

const date = '2024-02-29';
const noon = new Date(date + 'T12:00:00');
const body: Body = { date, kind: 'heightWeight', weight: 70, height: 180, age: 25, sex: 'male' };
const food: Food = {
  id: 'test',
  name: '테스트',
  source: '직접 입력',
  unit: 'g',
  basis: 100,
  kcal: 160,
  nutrients: { c: 16, p: 15, f: 4, na: 0 },
};
function entry(quantity: number, ref = food): Entry {
  return { id: 'entry', created: 0, version: 1, date, meal: 'lunch', food: ref, quantity };
}

describe('앱과 같은 기초대사량 계산과 섭취 목표', () => {
  it('적자 목표는 빈칸과 0을 구분하고 고정 목표는 숨은 오류 대신 이전 적자를 유지한다', () => {
    for (const invalid of ['', '1500', '3.5', '-1', 'a']) {
      expect(targetDeficit(invalid, 'expenditureMinusDeficit', 300)).toBeUndefined();
      expect(targetDeficit(invalid, 'fixed', 300)).toBe(300);
      expect(targetDeficit(invalid, 'fixedPlusExercise', 300)).toBe(300);
    }
    expect(targetDeficit('0', 'expenditureMinusDeficit', 300)).toBe(0);
    expect(targetDeficit('1000', 'fixed', 300)).toBe(1000);
  });
  it('키와 체중으로 계산할 때 성별과 만 나이를 반영한다', () => {
    expect(bmr(body)).toBe(1705);
    expect(bmr({ ...body, sex: 'female' })).toBe(1539);
    expect(bmr({ ...body, age: 18 })).toBeUndefined();
    expect(bmr({ ...body, age: 24.5 })).toBeUndefined();
    expect(bmr({ ...body, muscle: 71 })).toBeUndefined();
  });
  it('계산식에 맞는 체성분만 사용한다', () => {
    expect(bmr({ date, kind: 'fatFreeMass', value: 56 })).toBe(1732);
    expect(bmr({ date, kind: 'bodyFatPercent', weight: 70, value: 20 })).toBe(1732);
    expect(bmr({ date, kind: 'measuredBmr', value: 1630 })).toBe(1630);
    expect(bmr({ date, kind: 'weightOnly', weight: 70 })).toBeUndefined();
    expect(bmr({ date, kind: 'fatFreeMass', value: 75, weight: 70 })).toBeUndefined();
    expect(bmr({ date, kind: 'bodyFatPercent', value: 100, weight: 70 })).toBeUndefined();
  });
  it('생활 활동 추정치는 오늘 경과한 시간에 비례하고 적자에는 하한이 있다', () => {
    const current = energy(body, defaults, {}, 0, 240, date, noon);
    expect(current).toMatchObject({ protein: 112, target: 1917, left: 1677, soFar: 1108.25 });
    expect(energy(body, defaults, { life: 0, exercise: 0 }, 12, 0, date, noon)).toMatchObject({
      exercise: 0,
      life: 0,
      target: 1705,
      soFar: 852.5,
    });
    expect(energy(body, defaults, {}, 0, 0, shiftDay(date, 1), noon).soFar).toBeUndefined();
    expect(shiftDay(date, 1)).toBe('2024-03-01');
  });
  it('목표와 운동량이 없을 때 임의의 목표를 만들지 않는다', () => {
    expect(energy(undefined, defaults, {}, 0, 30, date, noon).target).toBeUndefined();
    expect(energy(undefined, { ...defaults, fixed: 1800 }, {}, 0, 0, date, noon).target).toBe(1800);
    expect(
      energy(body, { ...defaults, mode: 'fixed', fixed: 1800 }, { exercise: 100 }, 10, 0, date, noon)
        .target,
    ).toBe(1800);
    expect(
      energy(
        body,
        { ...defaults, mode: 'fixedPlusExercise', fixed: 1800 },
        { exercise: 100 },
        10,
        0,
        date,
        noon,
      ).target,
    ).toBe(1900);
    expect(strengthEstimate(10, 70)).toBe(87.5);
    expect(strengthEstimate(200, 70)).toBe(350);
  });
});

describe('식사 기록', () => {
  it('섭취량 환산과 하루 총합에서 정확한 0.5 kcal가 아래로 반올림되지 않는다', () => {
    const chicken = entry(115, { ...food, kcal: 110 });
    expect(kcal(chicken)).toBe(126.5);
    expect(totals([chicken]).calories).toBe(127);
    expect(totals([entry(57, { ...food, kcal: 150 })]).calories).toBe(86);
    const light = { ...food, kcal: 1 };
    expect(totals([entry(3, light), entry(29, light), entry(18, light)]).calories).toBe(1);
    expect(totals([entry(49.9999, light)]).calories).toBe(0);
    expect(totals([chicken, chicken]).calories).toBe(253);
    const portions = [entry(100, { ...food, kcal: 350.2 }),
      ...Array.from({ length: 7 }, () => entry(26, { ...food, kcal: 15 }))];
    expect(totals(portions).calories).toBe(378);
    expect(totals(portions.reverse()).calories).toBe(378);
  });
  it('같은 비중의 탄단지에 앱과 같은 순서로 반올림 잔여분을 배정한다', () => {
    const equal = { ...food, kcal: 108, nutrients: { c: 9, p: 9, f: 4 } };
    expect(totals([entry(100, equal)]).shares).toEqual([33, 34, 33]);
    expect(totals([entry(100, { ...equal, nutrients: { c: 0, p: 0, f: 0 } })]).shares).toBeUndefined();
  });
  it('기준량에 따라 환산한 후 합계에서 한 번만 반올림한다', () => {
    expect(totals([entry(1), entry(1)]).calories).toBe(3);
    const sum = totals([entry(150)]);
    expect(sum.grams).toMatchObject({ c: 24, p: 22.5, f: 6, na: 0 });
    expect(sum.calories).toBe(240);
    expect(sum.shares).toEqual([40, 38, 22]);
    expect(sum.missing.has('na')).toBe(false);
    expect(sum.missing.has('ca')).toBe(true);
  });
  it('추정 범위와 일부만 있는 영양 정보를 유지한다', () => {
    const sum = totals([
      entry(50, { ...food, nutrients: { _e: { p: [10, 8, 12, 1, '', ''] }, _r: { kcal: [0.9, 1.1] } } }),
      entry(100),
    ]);
    expect(sum.estimated.has('p')).toBe(true);
    expect(sum.missing.has('c')).toBe(true);
    expect(sum.bounds.p).toEqual([19, 21]);
    expect([sum.low, sum.high]).toEqual([232, 248]);
  });
  it('빈칸과 0을 구별하고 잘못된 양·영양값·열량 차이를 감지한다', () => {
    expect(amount('')).toBeUndefined();
    expect(amount('0')).toBe(0);
    expect(amount('0.5')).toBe(0.5);
    expect(amount('-5')).toBeNaN();
    expect(validFood(food, 0)).toBe(false);
    expect(validFood({ ...food, kcal: 0 }, 1)).toBe(true);
    expect(validFood({ ...food, nutrients: { p: NaN } }, 100)).toBe(false);
    expect(checkLabel({ ...food, kcal: 50 })).toBe(true);
    expect(macroScore(food.nutrients, food)).toBe(0);
    expect(macroScore({ p: 10 }, food)).toBe(Infinity);
  });
  it('바코드 자리수, 검증 숫자, 빈 번호를 확인한다', () => {
    expect(validBarcode('4006381333931')).toBe(true);
    expect(validBarcode('4006381333932')).toBe(false);
    expect(validBarcode('00000000')).toBe(false);
    expect(validBarcode('400638')).toBe(false);
  });
});
