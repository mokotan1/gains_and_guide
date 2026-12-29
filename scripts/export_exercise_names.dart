// Keep the standalone web build independent of Flutter and the API server.
import 'dart:convert';
import 'dart:io';

import '../lib/core/data/exercise_name_ko.dart';

void main(List<String> args) {
  final source = File('assets/data/exercises.json');
  final target = File('apps/web/scripts/exercise_name_ko.json');
  final exercises = jsonDecode(source.readAsStringSync())['exercises'] as List;
  final names = <String, String>{};
  for (final exercise in exercises) {
    final id = exercise['name'] as String;
    names[id] = ExerciseNameKo.get(id);
  }
  final output = const JsonEncoder.withIndent('  ').convert(names);
  if (args.contains('--check')) {
    if (!target.existsSync() ||
        target.readAsStringSync().replaceAll('\r\n', '\n') != output) {
      stderr.writeln('Run dart scripts/export_exercise_names.dart');
      exitCode = 1;
    }
    return;
  }
  target.writeAsStringSync(output);
}
