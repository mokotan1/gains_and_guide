import { expect, test } from 'vitest';
import { completed, newSession, search, summary, validSet } from './workout';

test('빈 세트와 미완료 세트는 합계와 저장에서 제외한다', () => {
  const draft = newSession();
  const [a, b, c] = draft.movements[0].sets;
  for (const set of [a, b, c]) Object.assign(set, {kg:'60', reps:'5', done:set !== c});
  expect(summary(draft.movements)).toEqual({ count:2, total:3, reps:10, volume:600 });
  expect(completed(draft).movements[0].sets).toHaveLength(2);
  expect(draft.movements[0].sets).toHaveLength(3);
});

test('맨몸 운동과 소수 중량을 허용하고 잘못된 횟수와 공백을 거부한다', () => {
  const check = (kg: string, reps: string) => validSet({ key:'a', kg, reps, done:false });
  expect(check('0','12')).toBe(true);
  expect(check('62.5','5')).toBe(true);
  for (const pair of [['','10'], ['-1','3'], ['20','0'], ['20','2.5'], ['1e3','5']]) {
    expect(check(pair[0],pair[1])).toBe(false);
  }
});

test('한글 띄어쓰기와 영문 대소문자를 무시한다', () => {
  const exercises = [{ name:'백 스쿼트', id:'Barbell Squat' }];
  expect(search(exercises,'백스쿼트')).toEqual(exercises);
  expect(search(exercises,'barbell')).toEqual(exercises);
});
