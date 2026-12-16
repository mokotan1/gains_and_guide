import 'dart:convert';

/// Immutable at enrolment. Reapplying even the same template starts a new run.
class RoutineRun {
  final String id, program, title, start;
  final List<int> weekdays;
  const RoutineRun(
      this.id, this.program, this.title, this.start, this.weekdays);

  String encode() => jsonEncode([id, program, title, start, weekdays]);

  static RoutineRun? decode(Object? encoded) {
    if (encoded is! String) return null;
    try {
      final data = jsonDecode(encoded);
      if (data
          case [
            String id,
            String program,
            String title,
            String start,
            List days
          ]) {
        if (id.isNotEmpty &&
            program.isNotEmpty &&
            title.isNotEmpty &&
            DateTime.tryParse(start) != null &&
            days.every((d) => d is int && d >= 1 && d <= 7)) {
          return RoutineRun(id, program, title, start,
              days.cast<int>().toSet().toList()..sort());
        }
      }
    } on FormatException {
      // Bad optional metadata must not make an old workout unreadable.
    }
    return null;
  }
}
