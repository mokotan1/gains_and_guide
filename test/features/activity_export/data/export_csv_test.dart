import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/activity_export/data/export_csv.dart';

void main() {
  test('쉼표·큰따옴표·여러 줄을 보존하고 CRLF로 행을 구분한다', () {
    expect(
      exportCsv([
        '이름',
        '내용'
      ], [
        ['스쿼트, 바벨', '말한 "무게"'],
        ['첫 줄\n둘째 줄', 'CR\rLF\r\n종료'],
      ]),
      '이름,내용\r\n'
      '"스쿼트, 바벨","말한 ""무게"""\r\n'
      '"첫 줄\n둘째 줄","CR\rLF\r\n종료"\r\n',
    );
  });

  test('텍스트 수식은 작은따옴표로 보호하되 숫자형 음수는 유지한다', () {
    expect(
      exportCsv([
        '값'
      ], [
        ['=SUM(A1:A2)'],
        ['+1'],
        ['-1'],
        ['@name'],
        ['  =1'],
        ['\tplain'],
        ['\rplain'],
        ['\nplain'],
        [-2.5],
        [0],
        [12.5],
      ]),
      "값\r\n'=SUM(A1:A2)\r\n'+1\r\n'-1\r\n'@name\r\n'  =1\r\n"
      "'\tplain\r\n\"'\rplain\"\r\n\"'\nplain\"\r\n-2.5\r\n0\r\n12.5\r\n",
    );
  });

  test('null과 빈값은 비워두고 CSV 계층은 BOM을 붙이지 않는다', () {
    final csv = exportCsv([
      '한글',
      '빈칸'
    ], [
      [null, ''],
    ]);
    expect(csv, '한글,빈칸\r\n,\r\n');
    expect(csv.startsWith('\uFEFF'), isFalse);
    expect(exportCsv(['열'], const []), '열\r\n');
  });
}
