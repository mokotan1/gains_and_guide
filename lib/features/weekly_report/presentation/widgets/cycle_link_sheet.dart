import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../../data/routine_progress_repository.dart';
import '../../domain/routine_progress.dart';
import 'progress_charts.dart';

typedef CycleEdit = ({TrainingEntry entry, CycleLink? link});

class CycleLinkSheet extends StatefulWidget {
  const CycleLinkSheet(this.book, {super.key});
  final ProgressBook book;
  @override
  State<CycleLinkSheet> createState() => _CycleLinkSheetState();
}

class _CycleLinkSheetState extends State<CycleLinkSheet> {
  late final items = widget.book.candidates;
  late final runs = widget.book.groups.where((g) => g.cycles).toList();
  late TrainingEntry selected;
  late int cycle, phase, first;
  late String run;
  late final fresh = const Uuid().v4();
  CycleLink? get existing =>
      widget.book.links.where((l) => l.source == selected.source).firstOrNull;
  @override
  void initState() {
    super.initState();
    run = runs.firstOrNull?.entries.first.link?.runId ?? fresh;
    // Prefer the most recent main lift over accessories recorded afterwards.
    choose(items
            .where((entry) =>
                entry.date == items.first.date &&
                (entry.sets.any((s) => s.plus) ||
                    widget.book.links
                        .any((l) => l.source == entry.source && l.phase == 3)))
            .firstOrNull ??
        items.first);
  }

  void choose(TrainingEntry e) {
    selected = e;
    final current = existing;
    run = current?.runId ?? run;
    final plus = e.sets.where((s) => s.plus).lastOrNull;
    final offset = plus == null ? null : plus.number - 2;
    first = [current?.first, offset, ...e.starts]
        .whereType<int>()
        .firstWhere(e.starts.contains);
    final previous = runs
        .where((g) => g.id == '531:$run')
        .firstOrNull
        ?.entries
        .where((r) => r.key == e.key && r.date.compareTo(e.date) < 0)
        .lastOrNull
        ?.link;
    final detected = const [5, 3, 1].indexOf(plus?.target ?? 0);
    phase = e.recovery
        ? 3
        : current?.phase ??
            (detected >= 0
                ? detected
                : previous == null
                    ? 0
                    : (previous.phase + 1) % 4);
    cycle = current?.cycle ??
        (previous == null
            ? 1
            : (previous.cycle + (phase <= previous.phase ? 1 : 0))
                .clamp(1, 99));
  }

  Widget select<T>(String label, T value, Map<T, String> choices,
          ValueChanged<T> changed) =>
      Padding(
          padding: const EdgeInsets.only(top: 14),
          child: DropdownButtonFormField<T>(
              key: ValueKey((label, value)),
              initialValue: value,
              isExpanded: true,
              isDense: value is! TrainingEntry,
              menuMaxHeight: 360,
              itemHeight: null,
              decoration: InputDecoration(labelText: label),
              items: [
                for (final item in choices.entries)
                  DropdownMenuItem(
                      value: item.key,
                      child: Text(item.value,
                          style: const TextStyle(fontSize: 16)))
              ],
              onChanged: (v) {
                if (v != null) setState(() => changed(v));
              }));
  @override
  Widget build(BuildContext context) {
    final l = CycleLink(selected.source, run, cycle, phase, first);
    final main = selected.attach(l);
    final conflict = runs
        .where((g) => g.id == '531:$run')
        .firstOrNull
        ?.at(selected.key, cycle, phase);
    final taken = conflict != null && conflict.link!.source != selected.source;
    return SafeArea(
        child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('5/3/1 기록 연결',
                      style: Theme.of(context).textTheme.titleLarge),
                  const Text('실제 메인 3세트와 원래 주차를 확인해 주세요. 준비 세트와 1RM 테스트는 제외해요.',
                      style: TextStyle(fontSize: 15)),
                  select(
                      '운동 기록',
                      selected,
                      {
                        for (final e in items)
                          e: '${e.date} · ${e.name}${widget.book.links.any((l) => l.source == e.source) ? " ✓" : ""}'
                      },
                      choose),
                  select('진행 이력', run, {
                    for (final g in runs)
                      g.entries.first.link!.runId:
                          '${g.entries.first.date}부터 · ${g.cycleNumbers.last}사이클',
                    fresh: '새 이력으로 시작'
                  }, (v) {
                    run = v;
                    if (v == fresh) cycle = 1;
                  }),
                  select(
                      '사이클',
                      cycle,
                      {for (int i = 1; i <= 99; i++) i: '$i사이클'},
                      (v) => cycle = v),
                  select(
                      '주차',
                      phase,
                      {
                        for (int i = selected.recovery ? 3 : 0; i < 4; i++)
                          i: '${i + 1}주차 · ${phaseLabels[i]}'
                      },
                      (v) => phase = v),
                  select(
                      '메인 세트',
                      first,
                      {for (final i in selected.starts) i: '$i~${i + 2}세트'},
                      (v) => first = v),
                  const SizedBox(height: 12),
                  if (main != null)
                    for (final (i, s) in main.sets.indexed)
                      Text(
                          '${first + i}세트　${progressNumber(s.weight!)}kg × ${s.actual}회　목표 ${main.goal(i)}${phase != 3 && i == 2 ? "+" : ""}회',
                          style: const TextStyle(fontSize: 16)),
                  if (taken)
                    Text('${conflict.date}에 이미 연결한 단계예요. 주차나 이력을 확인해 주세요.'),
                  const SizedBox(height: 16),
                  FilledButton(
                      onPressed: taken || main == null
                          ? null
                          : () => Navigator.pop<CycleEdit>(
                              context, (entry: selected, link: l)),
                      child: const Text('연결 저장')),
                  if (existing != null)
                    TextButton(
                        onPressed: () => Navigator.pop<CycleEdit>(
                            context, (entry: selected, link: null)),
                        child: const Text('연결만 해제하고 원본 유지')),
                ])));
  }
}
