import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/routine/domain/beginner_program_catalog.dart';

void main() {
  test('six distinct starter cycles contain valid original prescriptions', () {
    final programs = beginnerPrograms();
    expect(programs, hasLength(6));
    expect(programs.map((p) => p.id).toSet(), hasLength(6));
    final ids = <String>{};
    for (final p in programs) {
      expect(p.sourceUrl, startsWith('https://'));
      expect(p.progression, isNotEmpty);
      expect([p.stable, p.mild, p.high].every((s) => s.isNotEmpty), isTrue);
      for (final day in p.weeklyExercises.entries) {
        expect(day.key, inInclusiveRange(1, 7));
        for (final e in day.value) {
          expect(ids.add(e.id), isTrue, reason: 'duplicate ${e.id}');
          expect(e.sets, greaterThan(0));
          expect(e.reps, greaterThan(0));
          expect(e.weight, 0);
          if (e.isCardio) expect(e.isBodyweight, isTrue);
        }
      }
    }
  });
  test('weight management includes weights; habits need no external loads', () {
    final p = beginnerPrograms();
    final diet = p.first.weeklyExercises.values.expand((v) => v);
    expect(diet.any((e) => !e.isBodyweight && !e.isCardio), isTrue);
    expect(diet.any((e) => e.isCardio), isTrue);
    expect(
        p.last.weeklyExercises.values
            .expand((v) => v)
            .every((e) => e.isBodyweight),
        isTrue);
    expect(p[2].weeklyExercises.keys.toList(), [1, 4]);
  });
}
