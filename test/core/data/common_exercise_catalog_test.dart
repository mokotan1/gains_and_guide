import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/data/common_exercise_catalog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('additions are distinct and every alias targets a real catalog exercise',
      () async {
    final seed =
        jsonDecode(await rootBundle.loadString('assets/data/exercises.json'))
            as Map<String, dynamic>;
    final legacy = (seed['exercises'] as List)
        .map((row) => (row as Map)['name'] as String)
        .toSet();
    final additions =
        CommonExerciseCatalog.additions.map((e) => e.name).toList();
    expect(additions.toSet(), hasLength(additions.length));
    expect(additions.toSet().intersection(legacy), isEmpty);
    final all = {...legacy, ...additions};
    for (final target in CommonExerciseCatalog.aliases.keys) {
      expect(all, contains(target), reason: 'Unresolvable alias: $target');
    }
    for (final entry in CommonExerciseCatalog.additions) {
      expect(entry.koreanName, isNotEmpty);
      expect(entry.instructions, isNotEmpty);
    }
  });
}
