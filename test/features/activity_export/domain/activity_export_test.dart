import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/activity_export/domain/activity_export.dart';

ActivityExportDocument document({
  int strength = 0,
  int cardio = 0,
  int food = 0,
  int plans = 0,
  List<ActivityExportFile> files = const [],
}) =>
    ActivityExportDocument(
      title: '기록',
      summary: '요약',
      details: '상세',
      strengthSetCount: strength,
      cardioRecordCount: cardio,
      foodRecordCount: food,
      planDayCount: plans,
      files: files,
    );

void main() {
  test('계획은 실제 활동 기록 유무에 포함하지 않는다', () {
    expect(document().hasRecords, isFalse);
    expect(document(plans: 30).hasRecords, isFalse);
    expect(document(strength: 1).hasRecords, isTrue);
    expect(document(cardio: 1).hasRecords, isTrue);
    expect(document(food: 1).hasRecords, isTrue);
  });

  test('세트 중량과 식단은 기본 포함하고 현재 신체 프로필은 제외한다', () {
    final options = ActivityExportOptions(
      start: DateTime(2026, 12, 1),
      end: DateTime(2026, 12, 4),
    );
    expect(options.includeNutrition, isTrue);
    expect(options.includeRecordedWeights, isTrue);
    expect(options.includeBodyProfile, isFalse);
    expect(options.review, isNull);
  });

  test('완성된 문서는 원본 파일 목록 변경의 영향을 받지 않는다', () {
    const file = ActivityExportFile(
      name: 'details.txt',
      mimeType: 'text/plain',
      content: '상세 기록',
    );
    final source = [file];
    final result = document(files: source);
    source.clear();
    expect(result.files.single, same(file));
    expect(() => result.files.clear(), throwsUnsupportedError);
  });
}
