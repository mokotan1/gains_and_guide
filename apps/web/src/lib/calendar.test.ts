import { expect, it } from 'vitest';
import { bounds, parseExercises, readIcs, sessionId } from './calendar';

const day = '2026-12-30';
const fixture = [
  'BEGIN:VCALENDAR', 'BEGIN:VEVENT', 'UID:event-1', 'DTSTART;VALUE=DATE:20261230',
  'SUMMARY:하체', 'DESCRIPTION:백 스쿼트 60kg 3세트 8회', 'END:VEVENT',
  'BEGIN:VEVENT', 'UID:event-2', 'DTSTART:20261230T110000Z', 'RRULE:FREQ=WEEKLY', 'END:VEVENT',
  'BEGIN:VEVENT','UID:event-3','DTSTART:20261230','STATUS:CANCELLED','END:VEVENT','END:VCALENDAR',
].join('\r\n');

it('달력 날짜로 93일까지만 허용하고 잘못된 기간을 거절한다', () => {
  expect(bounds('2026-01-01','2026-04-03').timeMax).toBeTruthy();
  expect(() => bounds('2026-01-01','2026-04-04')).toThrow();
  expect(() => bounds('2026-02-30','2026-03-03')).toThrow();
  expect(() => bounds(day,'2026-12-29')).toThrow();
});

it('종일 일정의 날짜를 지키고 취소 및 미지원 반복 일정을 가져오지 않는다', async () => {
  const {rows, skipped} = readIcs(fixture,day,day);
  expect(skipped).toBe(1);
  expect(rows).toHaveLength(1);
  expect(rows[0].date).toBe(day);
  const id = await sessionId(rows[0].uid);
  expect(id).not.toContain('event-1');
  expect(await sessionId(JSON.stringify(['event-1',null]))).toBe(id);
  expect(await sessionId(JSON.stringify(['event-1',day]))).not.toBe(id);
  const [movement] = parseExercises(rows[0],[{id:'Barbell Squat',name:'백 스쿼트'}]);
  expect(movement.sets).toHaveLength(3);
  expect(movement.sets[0]).toMatchObject({kg:'60',reps:'8',done:false});
});

it('미확정 중량과 횟수를 만들어내지 않는다', () => {
  const row = readIcs(fixture,day,day).rows[0];
  const [item] = parseExercises({...row,notes:'스쿼트'},[{id:'Barbell Squat',name:'백 스쿼트'}]);
  expect(item.sets[0]).toMatchObject({kg:'',reps:'',done:false});
});
