import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';

Exercise _planned({bool cardio = false}) => Exercise.initial(
    id: 'exercise',
    name: cardio ? '걷기' : '스쿼트',
    sets: 2,
    reps: cardio ? 20 : 10,
    weight: cardio ? 0 : 22,
    isCardio: cardio);

void main() {
  test('기본 및 기존 JSON은 실제값을 null로 두고 계획을 보존한다', () {
    final planned = _planned(cardio: true);
    expect(planned.setActualReps, [null, null]);
    final legacyJson = planned.toJson()..remove('setActualReps');
    final legacy = Exercise.fromJson(legacyJson);
    expect(legacy.setReps, [20, 20]);
    expect(legacy.setActualReps, [null, null]);
  });

  test('유산소 20분 계획·7분 수행과 근력 10회 계획·8/0회 미달을 왕복한다', () {
    final cardio = _planned(cardio: true)
        .copyWith(setStatus: [true, false], setActualReps: [7, null]);
    final strength = _planned().copyWith(
        setStatus: [true, true],
        setFailed: [true, true],
        setActualReps: [8, 0]);
    for (final exercise in [cardio, strength]) {
      final restored = Exercise.fromJson(
          jsonDecode(jsonEncode(exercise.toJson())) as Map<String, dynamic>);
      expect(restored.toJson(), exercise.toJson());
      expect(restored.setReps, exercise.isCardio ? [20, 20] : [10, 10]);
    }
    expect(strength.setActualReps, [8, 0]);
  });

  test('세트수 변경과 짧거나 긴 입력은 길이를 맞추며 스냅샷은 불변이다', () {
    final source = <int?>[7];
    final exercise = _planned(cardio: true).copyWith(setActualReps: source);
    source[0] = 9;
    expect(exercise.setActualReps, [7, null]);
    expect(exercise.copyWith(sets: 3).setActualReps, [7, null, null]);
    expect(exercise.copyWith(sets: 1).setActualReps, [7]);
    expect(exercise.copyWith(setActualReps: [7, 8, 9]).setActualReps, [7, 8]);
    expect(exercise.copyWith(setActualReps: []).setActualReps, [null, null]);
    expect(() => exercise.setActualReps[0] = 10, throwsUnsupportedError);
  });

  test('실제값은 0 이상의 정수 또는 null이며 손상된 JSON을 거부한다', () {
    for (final invalid in [
      -1,
      1.5,
      'bad',
      double.nan,
      double.infinity,
      true,
      <String, Object>{}
    ]) {
      expect(
          () => Exercise.fromJson({
                ..._planned().toJson(),
                'setActualReps': [invalid]
              }),
          throwsA(isA<ExerciseParseException>()));
    }
    expect(
        () => Exercise.fromJson({..._planned().toJson(), 'setActualReps': 7}),
        throwsA(isA<ExerciseParseException>()));
    expect(() => _planned().copyWith(setActualReps: [-1]), throwsArgumentError);
    expect(
        Exercise.fromJson({
          ..._planned().toJson(),
          'setActualReps': [7.0, '8']
        }).setActualReps,
        [7, 8]);
  });
}
