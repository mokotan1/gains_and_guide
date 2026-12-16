import 'dart:convert';
import 'dart:math' as math;
import '../../../core/domain/health/recorded_activity_energy.dart';

enum RunKind {
  outdoor('실외 러닝'),
  treadmill('트레드밀'),
  stairs('천국의 계단'),
  cycle('실내 사이클'),
  elliptical('일립티컬'),
  rowing('로잉머신'),
  other('기타 유산소');

  const RunKind(this.label);
  final String label;
  bool get running => this == outdoor || this == treadmill;
  static RunKind forName(String name) {
    final key = name.toLowerCase().replaceAll(RegExp(r'[\s,()]'), '');
    if (RegExp('트레드밀|[러런]닝머신|treadmill').hasMatch(key)) return treadmill;
    if (RegExp('스텝밀|천국의계단|계단머신|스테어|stairmaster|powerstairs').hasMatch(key) ||
        key == '계단') {
      return stairs;
    }
    if (RegExp(
            '실내사이클|실내자전거|고정식자전거|스피닝|리컴번트바이크|에어바이크|bicyclingstationary|airresistancebike')
        .hasMatch(key)) {
      return cycle;
    }
    if (RegExp('일립티컬|elliptical').hasMatch(key)) return elliptical;
    if (RegExp('로잉|rowingstationary').hasMatch(key)) return rowing;
    if (RegExp('^(실외|야외|트레일)?([런러]닝|조깅|달리기|running|jogging)(/워킹)?\$')
        .hasMatch(key)) {
      return outdoor;
    }
    return other;
  }
}

String runTime(int seconds) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${seconds >= 3600 ? "${seconds ~/ 3600}:" : ""}${two(seconds ~/ 60 % 60)}:${two(seconds % 60)}';
}

class RunSegment {
  const RunSegment(
      {required this.seconds,
      this.speed,
      this.incline,
      this.level,
      this.rpm,
      this.watts,
      this.floors,
      this.metres});
  final int seconds;
  final double? speed, incline, level, rpm, watts, floors, metres;
  double? get distance =>
      metres ?? (speed == null ? null : speed! * seconds / 3.6);
  double? get kmh =>
      speed ?? (seconds > 0 && metres != null ? metres! * 3.6 / seconds : null);
  String get pace =>
      (distance ?? 0) > 0 ? runTime((seconds * 1000 / distance!).round()) : '—';
  Map<String, dynamic> toJson() => {
        'seconds': seconds,
        if (speed != null) 'speed': speed,
        if (incline != null) 'incline': incline,
        if (level != null) 'level': level,
        if (rpm != null) 'rpm': rpm,
        if (watts != null) 'watts': watts,
        if (floors != null) 'floors': floors,
        if (metres != null) 'metres': metres
      };
  factory RunSegment.fromJson(Map<String, dynamic> j) {
    double? n(String k) => (j[k] as num?)?.toDouble();
    return RunSegment(
        seconds: j['seconds'] as int,
        speed: n('speed'),
        incline: n('incline'),
        level: n('level'),
        rpm: n('rpm'),
        watts: n('watts'),
        floors: n('floors'),
        metres: n('metres'));
  }
}

class RunRecord {
  const RunRecord(
      {required this.kind,
      required this.segments,
      this.machineKm,
      this.rpe,
      this.startedAt,
      this.endedAt,
      this.course,
      this.points = const [],
      this.id,
      this.weightKg,
      this.savedSplits,
      this.savedAscent});
  final RunKind kind;
  final List<RunSegment> segments;
  final String? course, id;
  final DateTime? startedAt, endedAt;
  final double? machineKm, weightKg, savedAscent;
  final List<RunSegment>? savedSplits;
  final int? rpe;
  final List<Map<String, dynamic>> points;
  int get seconds => segments.fold(0, (n, s) => n + s.seconds);
  double? get km {
    if (machineKm != null) return machineKm;
    if (segments.any((s) => s.distance == null)) return null;
    final total = segments.fold(0.0, (n, s) => n + s.distance!);
    return total > 0 ? total / 1000 : null;
  }

  double? get averageSpeed =>
      km == null || seconds <= 0 ? null : km! * 3600 / seconds;
  double? get averageIncline =>
      seconds == 0 || segments.any((s) => s.incline == null)
          ? null
          : segments.fold(0.0, (n, s) => n + s.seconds * s.incline!) / seconds;
  double? get ascent {
    if (savedAscent != null) return savedAscent;
    if (kind == RunKind.treadmill &&
        averageIncline != null &&
        segments.every((s) => s.distance != null)) {
      return segments.fold<double>(
          0.0, (n, s) => n + s.distance! * math.max(0, s.incline!) / 100);
    }
    if (kind != RunKind.outdoor) return null;
    double? previous;
    double? total;
    for (final p in points) {
      if (p['breakBefore'] == true) previous = null;
      final a = (p['altitude'] as num?)?.toDouble();
      if (a == null || !a.isFinite) continue;
      if (previous == null) {
        previous = a;
        continue;
      }
      // Ignore small vertical jitter. Never bridge a GPS gap.
      total ??= 0;
      if ((a - previous).abs() >= 3) {
        total += math.max(0.0, a - previous);
        previous = a;
      }
    }
    return total;
  }

  List<RunSegment> get splits {
    if (savedSplits != null) return savedSplits!;
    if (points.length < 2 || km == null) return const [];
    final result = <RunSegment>[];
    var mark = 1000, last = 0;
    double prevM = 0, prevS = 0;
    for (final p in points) {
      final m = (p['metres'] as num).toDouble(),
          s = (p['seconds'] as num).toDouble();
      if (!m.isFinite ||
          !s.isFinite ||
          m < prevM ||
          s < prevS ||
          s > seconds + 1) {
        continue;
      }
      while (m >= mark && m > prevM && mark <= km! * 1000) {
        final at = (prevS + (s - prevS) * (mark - prevM) / (m - prevM))
            .round()
            .clamp(last, seconds);
        result.add(RunSegment(seconds: at - last, metres: 1000));
        last = at;
        mark += 1000;
      }
      prevM = m;
      prevS = s;
    }
    final remaining = km! * 1000 - (mark - 1000);
    if (remaining > 0.01 && seconds > last) {
      result.add(RunSegment(seconds: seconds - last, metres: remaining));
    }
    return result;
  }

  // https://www.nature.com/articles/s44437-026-00004-3
  // ACSM treadmill equations. Blend gait in the transition range. Unknown
  // machine levels are never percentages. Net activity excludes resting energy.
  double? estimatedKcal(double? kg) {
    if (kg == null || !kg.isFinite || kg <= 0 || seconds <= 0) return null;
    var total = 0.0;
    for (final s in segments) {
      double met;
      final v = s.kmh;
      if (kind.running && v != null && v > 0 && v <= 40) {
        final m = v * 1000 / 60, grade = math.max(0.0, (s.incline ?? 0) / 100);
        final blend = ((m - 100) / 34).clamp(0.0, 1.0);
        met = 1 +
            m *
                ((1 - blend) * (.1 + 1.8 * grade) + blend * (.2 + .9 * grade)) /
                3.5;
      } else {
        met = switch (kind) {
          RunKind.treadmill || RunKind.outdoor => (rpe ?? 5) <= 4 ? 3.5 : 7.5,
          RunKind.stairs => 9.3,
          RunKind.cycle => 6.8,
          RunKind.elliptical || RunKind.rowing => 5.0,
          RunKind.other => 0.0,
        };
      }
      if (met <= 1) return null;
      total += netActivityKcal(met, kg, Duration(seconds: s.seconds));
    }
    return total.isFinite && total > 0 ? total : null;
  }

  RunRecord identified(String key, double? kg) => RunRecord(
      kind: kind,
      segments: segments,
      startedAt: startedAt,
      endedAt: endedAt,
      course: course,
      machineKm: machineKm,
      rpe: rpe,
      points: points,
      id: key,
      weightKg: kg);
  Map<String, dynamic> toJson({bool includePoints = false}) => {
        'kind': kind.name,
        'segments': segments.map((s) => s.toJson()).toList(),
        if (id != null) 'id': id,
        if (course != null) 'course': course,
        if (rpe != null) 'rpe': rpe,
        if (machineKm != null) 'machineKm': machineKm,
        if (weightKg != null) 'weightKg': weightKg,
        if (startedAt != null) 'start': startedAt!.toUtc().toIso8601String(),
        if (endedAt != null) 'end': endedAt!.toUtc().toIso8601String(),
        if (kind == RunKind.outdoor)
          'splits': splits.map((s) => s.toJson()).toList(),
        if (kind == RunKind.outdoor) 'ascent': ascent,
        if (includePoints && points.isNotEmpty) 'points': points,
      };
  factory RunRecord.fromJson(Map<String, dynamic> j) {
    List<RunSegment> read(List a) => a
        .map((v) => RunSegment.fromJson(Map<String, dynamic>.from(v as Map)))
        .toList();
    return RunRecord(
        kind: RunKind.values.byName(j['kind']),
        segments: read(j['segments']),
        machineKm: (j['machineKm'] as num?)?.toDouble(),
        weightKg: (j['weightKg'] as num?)?.toDouble(),
        id: j['id'],
        rpe: j['rpe'],
        course: j['course'],
        startedAt: DateTime.tryParse(j['start'] ?? '')?.toLocal(),
        endedAt: DateTime.tryParse(j['end'] ?? '')?.toLocal(),
        points: (j['points'] as List? ?? []).cast<Map<String, dynamic>>(),
        savedSplits: j['splits'] == null ? null : read(j['splits']),
        savedAscent: (j['ascent'] as num?)?.toDouble());
  }
  static RunRecord? decode(Object? raw) {
    if (raw == null) return null;
    try {
      final r = RunRecord.fromJson(
          (raw is String ? jsonDecode(raw) : raw) as Map<String, dynamic>);
      if (r.segments.isEmpty ||
          r.seconds > 86400 ||
          r.segments.any((s) => s.seconds <= 0)) {
        return null;
      }
      return r;
    } on Object {
      return null;
    }
  }
}
