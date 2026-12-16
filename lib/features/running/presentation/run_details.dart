import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/providers/repository_providers.dart';
import '../../nutrition/application/nutrition_providers.dart';
import '../../workout_review/application/session_review_providers.dart';
import '../domain/run_record.dart';
import '../data/run_store.dart';
import 'route_map.dart';

String _n(double v) => v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
String _segment(RunSegment s, RunKind kind) => [
      runTime(s.seconds),
      if (s.speed != null) '${_n(s.speed!)} km/h',
      if (s.incline != null) '경사 ${_n(s.incline!)}%',
      if (s.level != null)
        '${kind == RunKind.treadmill ? "경사 레벨" : kind == RunKind.stairs ? "레벨" : "저항"} ${_n(s.level!)}',
      if (s.floors != null) '${_n(s.floors!)}층',
      if (s.rpm != null) '${_n(s.rpm!)} RPM',
      if (s.watts != null) '${_n(s.watts!)} W',
      if (s.metres != null) '${_n(s.metres!)} m',
      if (kind == RunKind.rowing && (s.metres ?? 0) > 0)
        '${runTime((s.seconds * 500 / s.metres!).round())} /500m',
      if (kind == RunKind.outdoor && (s.metres ?? 0) > 0) '${s.pace} /km',
    ].join(' · ');

class RunSummary extends StatelessWidget {
  const RunSummary(
      {super.key,
      required this.run,
      this.planned = false,
      this.details = false});
  final RunRecord run;
  final bool planned, details;
  @override
  Widget build(BuildContext context) {
    final rows = run.kind == RunKind.outdoor && run.splits.isNotEmpty
        ? run.splits
        : run.segments;
    final summary = [
      if (planned) '계획',
      if (rows.length > 1) '${rows.length}구간',
      if (rows.length == 1 && !details && run.kind != RunKind.outdoor)
        _segment(rows.first, run.kind)
      else
        runTime(run.seconds),
      if (run.km != null)
        '${run.km!.toStringAsFixed(2)} km${run.machineKm != null ? " (기기)" : ""}',
      if (details && run.averageSpeed != null)
        '평균 ${_n(run.averageSpeed!)} km/h',
      if (details && run.kind.running && run.km != null)
        '${runTime((run.seconds / run.km!).round())} /km',
      if (run.averageIncline != null && (rows.length > 1 || details))
        '평균 경사 ${_n(run.averageIncline!)}%',
      if (details && run.ascent != null) '예상 상승 ${run.ascent!.round()} m',
    ].join(' · ');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(summary,
          style: details
              ? Theme.of(context).textTheme.bodyMedium
              : Theme.of(context).textTheme.bodySmall),
      if (details)
        for (final (i, s) in rows.indexed)
          Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('${i + 1}구간   ${_segment(s, run.kind)}',
                  style: Theme.of(context).textTheme.bodySmall)),
    ]);
  }
}

class RunDetails extends ConsumerStatefulWidget {
  const RunDetails(
      {super.key, required this.run, required this.id, required this.date});
  final RunRecord run;
  final int id;
  final String date;
  @override
  ConsumerState<RunDetails> createState() => _RunDetailsState();
}

typedef _Info = ({
  List<Map<String, dynamic>> points,
  List<Map<String, dynamic>> matches
});

class _RunDetailsState extends ConsumerState<RunDetails> {
  late final String owner;
  @override
  void initState() {
    super.initState();
    owner = ref.read(userIdentityProvider).userId;
  }

  late final Future<_Info> data = _read();
  Future<_Info> _read() async {
    final store = RunStore(await DatabaseHelper.instance.database, owner);
    return (
      points: await store.route(widget.id),
      matches: await store.matches(widget.id, widget.date)
    );
  }

  Future<void> _decide(Map<String, dynamic> h, bool merge) async {
    try {
      final db = await DatabaseHelper.instance.database;
      if (!mounted || owner != ref.read(userIdentityProvider).userId) return;
      await RunStore(db, owner).decide(widget.id, h, merge);
      if (!mounted) return;
      ref.read(sessionReviewRevisionProvider.notifier).state++;
      ref.read(nutritionRevisionProvider.notifier).state++;
      Navigator.pop(context);
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('연결 상태를 저장하지 못했어요.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.run;
    final kcal = r.estimatedKcal(r.weightKg);
    if (owner != ref.watch(userIdentityProvider).userId) {
      return Scaffold(
          appBar: AppBar(), body: const Center(child: Text('계정이 변경됐어요.')));
    }
    return Scaffold(
        appBar: AppBar(title: Text(r.kind.label)),
        body: SafeArea(
            child: ListView(padding: const EdgeInsets.all(16), children: [
          Text([
            widget.date,
            if (r.course?.isNotEmpty == true) r.course!,
            if (r.rpe != null) 'RPE ${r.rpe}',
            if (kcal != null) '추정 ${kcal.round()} kcal'
          ].join(' · ')),
          const SizedBox(height: 12),
          FutureBuilder<_Info>(
              future: data,
              builder: (context, snapshot) {
                final info = snapshot.data;
                if (info == null) {
                  return Text(snapshot.hasError
                      ? '경로와 연동 정보를 읽지 못했어요.'
                      : '상세 정보 불러오는 중');
                }
                return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (info.points.isNotEmpty) RouteMap(points: info.points),
                      for (final h in info.matches)
                        Builder(builder: (context) {
                          final paired = h['merged_into'] == widget.id;
                          final start = h['started_ms'] as int?;
                          return Card(
                              child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                            paired
                                                ? '건강 앱과 연결됨 · 1회 집계'
                                                : '같은 운동인지 확인해 주세요',
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium),
                                        Text([
                                          '건강 앱',
                                          if (start != null)
                                            TimeOfDay.fromDateTime(DateTime
                                                    .fromMillisecondsSinceEpoch(
                                                        start))
                                                .format(context),
                                          '${(h["duration_minutes"] as num).round()}분',
                                          if (h['distance_km'] != null)
                                            '${(h["distance_km"] as num).toStringAsFixed(2)} km',
                                          if (h['avg_heart_rate'] != null)
                                            '평균 심박 ${h["avg_heart_rate"]}'
                                        ].join(' · ')),
                                        TextButton(
                                            onPressed: () =>
                                                _decide(h, !paired),
                                            child: Text(paired
                                                ? '별도 운동으로 분리'
                                                : '같은 운동으로 연결')),
                                      ])));
                        }),
                    ]);
              }),
          const SizedBox(height: 12),
          Card(
              child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: RunSummary(run: r, details: true))),
        ])));
  }
}
