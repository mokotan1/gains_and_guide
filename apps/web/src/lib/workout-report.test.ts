import { expect, test } from 'vitest';
import { cardioWeeks, compareCardio, exerciseHistory, pace, performanceSeries, weeklySeries } from './workout-report';
import type { Session } from './workout';

function session(date: string, kg: string, reps = '8'): Session {
  return {
    id: date, date: date + 'T01:00:00Z', localDate: date,
    movements: [{ id: 'squat', key: date, name: '스쿼트', sets: [{ key: date, done: true, kg, reps }] }],
  };
}

test('같은 운동과 같은 반복 횟수의 연속 기록만 시간순으로 비교한다', () => {
  const [rows] = exerciseHistory([session('2026-04-04','26.5'),session('2026-04-02','25'),session('2026-04-01','20','10')]);
  expect(performanceSeries(rows,4).points.map(p => p.value)).toEqual([25,26.5]);
});

test('한 회차의 중복 종목을 합치고 미완료 세트를 제외하며 서로 다른 중량은 비교하지 않는다', () => {
  const item = session('2026-04-02','10');
  item.movements.push(session('2026-04-02','11').movements[0],session('2026-04-02','20').movements[0]);
  item.movements[2].sets[0].done = false;
  const [rows] = exerciseHistory([item]);
  expect(rows[0].sets).toHaveLength(2);
  expect(performanceSeries(rows,4).points[0].value).toBeNull();
  expect(item.movements[0].sets).toHaveLength(1);
});

test('맨몸 운동은 반복 수로 비교하며 미기록 주와 같은 날 두 세션을 구분한다', () => {
  const one = session('2026-04-06','0','12');
  const two = session('2026-04-05','0','8');
  two.localDate = '2026-04-06';
  const [rows] = exerciseHistory([one,two]);
  expect(performanceSeries(rows,2).points.map(p => p.value)).toEqual([8,12]);
  expect(weeklySeries(rows,'2026-04-06',2).points).toEqual([
    {date:'2026-03-30', value:null, days:0}, {date:'2026-04-06', value:20, days:1},
  ]);
});

test('맨몸과 중량이 섞인 주는 세트 수로 비교하며 종료일 이후 데이터는 제외한다', () => {
  const [rows] = exerciseHistory([
    session('2026-04-05','0'), session('2026-04-06','30'), session('2026-04-07','35'),
  ]);
  const result = weeklySeries(rows,'2026-04-06',2);
  expect(result.unit).toBe('세트');
  expect(result.points.map(p => p.value)).toEqual([1,1]);
});

test('분할 중량을 반올림하지 않고 실제 주간 훈련량을 합산한다', () => {
  const [rows] = exerciseHistory([session('2026-04-06','25.125'), session('2026-04-07','26.75')]);
  const result = weeklySeries(rows,'2026-04-07',2);
  expect(result.unit).toBe('kg·회');
  expect(result.points.at(-1)).toEqual({date:'2026-04-06', value:415, days:2});
});

const run = {
  id:'test',date:'2026-04-08',activity:'러닝',course:'A',minutes:30,distance:5,
  rpe:6,created:1,revision:'test',
};

test('같은 시간 비교를 우선하며 코스나 체감 강도가 다른 기록과 같은 날짜를 제외한다', () => {
  const previous = {...run,date:'2026-04-06',distance:4,course:' a ',rpe:7};
  const result = compareCardio(run,[previous,{...previous,course:'B',date:'2026-04-03'},
    {...previous,rpe:4,date:'2026-04-01'},run,{...run,minutes:24,date:'2026-04-07'}]);
  expect(result).toEqual({unit:'km',series:[{date:previous.date,value:4},{date:run.date,value:5}]});
  expect(compareCardio({...run,course:''},[previous])).toBeNull();
});

test('같은 거리 비교와 분당 페이스, 시간이 없거나 강도가 없는 회차를 구분한다', () => {
  expect(compareCardio(run,[{...run,date:'2026-04-07',minutes:31}])?.unit).toBe('분');
  expect(pace({...run,minutes:28})).toBe('5:36 /km');
  expect(pace({...run,minutes:undefined})).toBe('—');
  const weeks = cardioWeeks([run,{...run,rpe:undefined},{...run,minutes:undefined}],run.date);
  expect(weeks.at(-1)).toMatchObject({count:3,minutes:60,load:180,rated:1,timed:2});
  expect(weeks.at(-2)?.minutes).toBeNull();
});
