import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/workout_review/data/session_review_repository.dart';
import 'package:gains_and_guide/features/workout_review/domain/session_review_generator.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DatabaseHelper helper;
  late SessionReviewRepository repository;
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    SharedPreferences.setMockInitialValues({});
    helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    repository = SessionReviewRepository(database: helper);
  });
  tearDown(() async => (await helper.database).close());

  test('날짜별 평가를 재시작 후에도 보존하고 계정별로 분리한다', () async {
    final monday =
        SessionReviewGenerator.generate(date: '2026-11-30', exercises: []);
    final wednesday =
        SessionReviewGenerator.generate(date: '2026-12-02', exercises: []);
    await repository.save('first/user', monday);
    await repository.save('first/user', wednesday);
    final reopened = SessionReviewRepository(database: helper);
    expect((await reopened.loadForDate('first/user', monday.date))!.toJson(),
        monday.toJson());
    expect((await reopened.loadLatest('first/user'))!.date, wednesday.date);
    expect(await reopened.loadForDate('second/user', monday.date), isNull);
    expect(await reopened.loadLatest('first%2Fuser'), isNull);
    expect(await reopened.loadForDate('first/user', '2026-12-01'), isNull);
    // Saving an older date does not change the latest date.
    await reopened.save('first/user', monday);
    expect((await reopened.loadLatest('first/user'))!.date, wednesday.date);
  });

  test('기존 계정 소유 최근 평가를 날짜별 보관함으로 옮긴다', () async {
    final old =
        SessionReviewGenerator.generate(date: '2026-12-03', exercises: []);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('session_review_v1_u',
        jsonEncode({'version': 1, 'review': old.toJson()}));
    expect(await repository.loadLatest('other'), isNull);
    expect(
        (await repository.loadForDate('u', old.date))!.toJson(), old.toJson());
    expect(prefs.containsKey('session_review_v1_u'), isFalse);
    await repository.save('u',
        SessionReviewGenerator.generate(date: '2026-12-04', exercises: []));
    expect((await repository.loadForDate('u', old.date))!.date, old.date);
  });

  test('손상되거나 버전이 다른 평가는 보여주지 않는다', () async {
    final prefs = await SharedPreferences.getInstance();
    for (final value in [
      'not json',
      '{"version":2,"review":{}}',
      '{"version":1,"review":{}}'
    ]) {
      await prefs.setString('session_review_v1_u', value);
      expect(await repository.loadLatest('u'), isNull);
    }
    await helper.saveSessionReview('u', '2026-12-04', 'not json');
    expect(await repository.loadForDate('u', '2026-12-04'), isNull);
  });
}
