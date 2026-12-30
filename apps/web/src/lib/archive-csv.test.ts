import { expect, it } from 'vitest';
import { archiveCsv } from './archive-csv';

it('브라우저와 계정의 원본 기록을 한 건씩 보존한다', () => {
  const history = { id: 'A', localDate: '2026-12-30', movements: [
    { name: '스쿼트', sets: [{ kg: '40', reps: '8' }, { kg: '45', reps: '6' }] },
  ] };
  const workout = { id:'B', kind:'workout', data:{sets:[{name:'풀업', kg:0, reps:7}]} };
  const csv = archiveCsv({browser:{history:[history]}, account:{records:[workout]}});
  expect(csv.startsWith('\uFEFF"출처"')).toBe(true);
  expect(csv.split('\r\n')).toHaveLength(4);
  expect(csv).toContain('스쿼트 40kg × 8회 / 스쿼트 45kg × 6회');
  expect(csv).toContain('풀업 0kg × 7회');
  for (const row of [history,workout]) expect(csv).toContain(JSON.stringify(row).replaceAll('"','""'));
});

it('스프레드시트 명령과 인용 부호·쉼표·줄바꿈을 안전하게 처리한다', () => {
  const product = {id:'@x',name:'\t=SUM(1,2)\n"제품명"'};
  const csv = archiveCsv({browser:{products:[product]}});
  expect(csv).toContain("\u0027@x");
  expect(csv).toContain("\u0027\t=SUM(1,2) \"\"제품명\"\"");
  expect(csv.trim().split('\n')).toHaveLength(2);
  expect(csv).toContain(JSON.stringify(product).replaceAll('"','""'));
});

it('빈 목록도 헤더를 유지하고 긴 데이터는 별도 열로 이어진다', () => {
  expect(archiveCsv({}).trim().split('\n')).toHaveLength(1);
  const csv = archiveCsv({account:{legacy:[{notes:'가'.repeat(33000)}]}});
  expect(csv).toContain('원본 JSON 이어짐 3');
  expect(csv.match(/가/g)).toHaveLength(33000);
});
