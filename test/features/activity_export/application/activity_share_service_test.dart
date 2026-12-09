import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';
import 'package:gains_and_guide/features/activity_export/application/activity_share_service.dart';
import 'package:gains_and_guide/features/activity_export/domain/activity_export.dart';

ActivityExportDocument document(
        {bool empty = false, List<ActivityExportFile>? files}) =>
    ActivityExportDocument(
      title: '운동 현황 2026-12-04',
      summary: '근력 2세트, 유산소 12분',
      details: '세트별 상세 기록',
      strengthSetCount: empty ? 0 : 2,
      cardioRecordCount: 0,
      foodRecordCount: 0,
      planDayCount: 0,
      files: files ??
          const [
            ActivityExportFile(
                name: 'details_2026-12-04.txt',
                mimeType: 'text/plain',
                content: '운동 평가\n세트별 상세 기록'),
            ActivityExportFile(
                name: 'workouts_2026-12-04.csv',
                mimeType: 'text/csv',
                content: '날짜,운동\r\n2026-12-04,시티드 로우\r\n'),
          ],
    );

void main() {
  test('요약과 제목 및 iPad 공유 위치를 그대로 전달한다', () async {
    ShareParams? captured;
    final service = ActivityShareService(invoke: (params) async {
      captured = params;
      return const ShareResult('receiver', ShareResultStatus.success);
    });
    const origin = Rect.fromLTWH(10, 10, 120, 48);
    expect(await service.shareSummary(document(), origin: origin),
        ActivityShareOutcome.opened);
    expect(captured!.text, document().summary);
    expect(captured!.subject, document().title);
    expect(captured!.files, isNull);
    expect(captured!.sharePositionOrigin, origin);
  });

  test('상세 TXT/CSV의 실제 바이트와 파일 이름을 보존하고 CSV에는 BOM을 붙인다', () async {
    ShareParams? captured;
    final service = ActivityShareService(invoke: (params) async {
      captured = params;
      return const ShareResult('', ShareResultStatus.unavailable);
    });
    expect(await service.shareFiles(document()), ActivityShareOutcome.opened);
    expect(captured!.fileNameOverrides,
        ['details_2026-12-04.txt', 'workouts_2026-12-04.csv']);
    expect(utf8.decode(await captured!.files![0].readAsBytes()),
        document().files[0].content);
    final csv = await captured!.files![1].readAsBytes();
    expect(csv.take(3), [0xef, 0xbb, 0xbf]);
    expect(utf8.decode(csv.skip(3).toList()), document().files[1].content);
    expect(captured!.files![1].mimeType, 'text/csv');
  });

  test('취소와 미지원은 구분하고 예외 이후에도 다시 공유할 수 있다', () async {
    var calls = 0;
    final service = ActivityShareService(invoke: (_) async {
      calls++;
      if (calls == 1) return const ShareResult('', ShareResultStatus.dismissed);
      if (calls == 2) throw MissingPluginException();
      if (calls == 3) throw PlatformException(code: 'temporary');
      return const ShareResult('', ShareResultStatus.success);
    });
    expect(
        await service.shareSummary(document()), ActivityShareOutcome.dismissed);
    expect(await service.shareSummary(document()),
        ActivityShareOutcome.unavailable);
    await expectLater(
        service.shareSummary(document()), throwsA(isA<PlatformException>()));
    expect(await service.shareSummary(document()), ActivityShareOutcome.opened);
  });

  test('다른 화면에서 동시에 공유를 요청해도 네이티브 호출을 겹치지 않는다', () async {
    final pending = Completer<ShareResult>();
    var calls = 0;
    final service = ActivityShareService(invoke: (_) {
      calls++;
      return pending.future;
    });
    final first = service.shareSummary(document());
    await expectLater(service.shareFiles(document()), throwsStateError);
    expect(calls, 1);
    pending.complete(const ShareResult('', ShareResultStatus.dismissed));
    await first;
  });

  test('빈 기록과 잘못된 파일 이름은 네이티브 호출 전에 거부한다', () async {
    var calls = 0;
    final service = ActivityShareService(invoke: (_) async {
      calls++;
      return const ShareResult('', ShareResultStatus.success);
    });
    expect(() => service.shareSummary(document(empty: true)), throwsStateError);
    expect(
        () => service.shareFiles(document(files: const [
              ActivityExportFile(
                  name: '../other.txt', mimeType: 'text/plain', content: 'x'),
            ])),
        throwsArgumentError);
    expect(calls, 0);
  });
}
