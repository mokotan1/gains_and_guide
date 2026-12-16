import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../../core/presentation/app_card.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/routine_progress_repository.dart';
import '../../domain/routine_progress.dart';
import 'cycle_link_sheet.dart';
import 'progress_charts.dart';
import 'routine_chart.dart';

class _Plates extends CustomPainter {
  const _Plates();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(93, 69);
    canvas.rotate(-.38);
    final paint = Paint();
    void oval(double x, double r, int c) {
      canvas.drawOval(
          Rect.fromCenter(center: Offset(x, 0), width: r * 1.34, height: r * 2),
          paint..color = Color(c));
    }

    canvas.drawRect(const Rect.fromLTWH(0, -7, 104, 14),
        paint..color = const Color(0xff30605d));
    for (final (x, r) in const [(24.0, 58.0), (7.0, 57.0), (-9.0, 47.0)]) {
      oval(x + 8, r, 0xff2f605d);
      oval(x, r, 0xff497870);
      oval(x, r - 1.6, 0xff1c413f);
      oval(x, r * .84, 0xff497870);
      oval(x, r * .82, 0xff153431);
      oval(x, r * .69, 0xff25504c);
      oval(x, r * .40, 0xff42766d);
      oval(x, r * .32, 0xff12312f);
    }
    const bar = Rect.fromLTWH(-78, -10, 69, 20);
    canvas.drawRect(
        bar,
        Paint()
          ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xff739f95),
                Color(0xff396662),
                Color(0xff203f3d)
              ]).createShader(bar));
    oval(-9, 10, 0xff426b64);
    oval(-78, 10, 0xff719a91);
    oval(-78, 8, 0xff163330);
  }

  @override
  bool shouldRepaint(_Plates old) => false;
}

class RoutineProgressPanel extends StatefulWidget {
  const RoutineProgressPanel(
      {required this.book, required this.end, required this.onLink, super.key});
  final ProgressBook book;
  final String end;
  final Future<bool> Function(CycleEdit edit) onLink;
  @override
  State<RoutineProgressPanel> createState() => _RoutineProgressPanelState();
}

class _RoutineProgressPanelState extends State<RoutineProgressPanel> {
  String? groupId, exercise;
  int mode = 0, range = 4;
  int? selectedCycle, phase;
  List<ProgressGroup> get groups => widget.book.groups;
  ProgressGroup get group =>
      groups.where((g) => g.id == groupId).firstOrNull ?? groups.first;
  String get key {
    if (group.keys.contains(exercise)) return exercise!;
    if (group.cycles) {
      return group.entries.lastWhere((e) => e.link!.cycle == cycle).key;
    }
    return group.entries.firstWhere((e) => e.date == group.latest).key;
  }

  int get cycle => group.cycleNumbers.contains(selectedCycle)
      ? selectedCycle!
      : group.cycleNumbers.last;
  TrainingEntry? at(int p) => group.at(key, cycle, p);
  int get currentPhase =>
      phase ?? [2, 1, 0].where((i) => at(i) != null).firstOrNull ?? 0;
  ColorScheme get colors => Theme.of(context).colorScheme;
  static const small = TextStyle(fontSize: 15, height: 1.45);
  static const bold = TextStyle(fontSize: 16, fontWeight: FontWeight.w700);
  static const gap = SizedBox(height: 12);

  Future<void> connect() async {
    if (widget.book.candidates.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('중량을 기록한 메인 3세트가 필요해요. 운동을 마치거나 캘린더에서 실제 기록을 가져오세요.')));
      return;
    }
    final edit = await showModalBottomSheet<CycleEdit>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .9),
        builder: (_) => CycleLinkSheet(widget.book));
    if (edit == null || !mounted) return;
    if (await widget.onLink(edit) && mounted) {
      setState(() {
        groupId = edit.link == null ? null : '531:${edit.link!.runId}';
        selectedCycle = edit.link?.cycle;
        exercise = edit.entry.key;
        phase = edit.link?.phase == 3 ? null : edit.link?.phase;
        mode = 0;
      });
    }
  }

  Future<void> choose<T>(String title, Map<T, String> choices, T selected,
      ValueChanged<T> change) async {
    final value = await showModalBottomSheet<T>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
                child: ListView(shrinkWrap: true, children: [
              Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                  child: Text(title,
                      style: Theme.of(context).textTheme.titleLarge)),
              for (final item in choices.entries)
                ListTile(
                    selected: item.key == selected,
                    title: Text(item.value),
                    trailing:
                        item.key == selected ? const Icon(Icons.check) : null,
                    onTap: () => Navigator.pop(context, item.key)),
            ])));
    if (mounted && value != null) setState(() => change(value));
  }

  void chooseGroup() => choose(
          '루틴과 진행 이력',
          {
            for (final g in groups)
              g.id:
                  '${g.title}\n${g.run?.start ?? g.entries.first.date} ~ ${g.latest}'
          },
          group.id, (id) {
        groupId = id;
        exercise = null;
        selectedCycle = null;
        phase = null;
        range = 4;
      });
  Widget picker(String text, VoidCallback? onTap,
          {Color? color, double size = 18}) =>
      InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 42),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(
                    child: Text(text,
                        style: TextStyle(
                            fontSize: size,
                            height: 1.25,
                            color: color,
                            fontWeight: FontWeight.bold))),
                if (onTap != null)
                  Icon(Icons.keyboard_arrow_down_rounded,
                      size: 22, color: color),
              ])));
  Widget header() {
    final ids = group.cycles ? group.cycleNumbers : <int>[];
    final last = group.cycles
        ? group.entries
            .where((e) => e.link!.cycle == cycle)
            .map((e) => e.link!.phase)
            .reduce(math.max)
        : 0;
    return ColoredBox(
        color: AppTheme.navy,
        child: Stack(children: [
          if (MediaQuery.textScalerOf(context).scale(16) < 20)
            Positioned(
                right: group.cycles ? -10 : -44,
                bottom: -14,
                child: const CustomPaint(
                    size: Size(165, 122), painter: _Plates())),
          Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 18, 14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                        width: double.infinity,
                        child: Align(
                            alignment: Alignment.centerLeft,
                            child: picker(group.title, chooseGroup,
                                color: Colors.white, size: 25))),
                    if (group.cycles)
                      Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          children: [
                            picker(
                                '$cycle사이클 · ${last + 1}주차',
                                ids.length < 2
                                    ? null
                                    : () => choose(
                                            '사이클 선택',
                                            {
                                              for (final c in ids.reversed)
                                                c: '$c사이클'
                                            },
                                            cycle, (v) {
                                          selectedCycle = v;
                                          phase = null;
                                        }),
                                color: const Color(0xffd3e9e2),
                                size: 16),
                            if (last == 3)
                              const Text('디로드',
                                  style: TextStyle(
                                      color: Color(0xffffc5a3),
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600)),
                          ])
                    else
                      Text(
                          [
                            if (group.run?.weekdays.isNotEmpty == true)
                              '주 ${group.run!.weekdays.length}회',
                            '최근 기록 ${group.latest}'
                          ].join(' · '),
                          style:
                              small.copyWith(color: const Color(0xffd3e9e2))),
                  ]))
        ]));
  }

  @override
  Widget build(BuildContext context) {
    final button = TextButton.icon(
        onPressed: connect,
        icon: const Icon(Icons.link),
        label: const Text('5/3/1 기록 연결·수정', style: bold));
    if (groups.isEmpty) {
      return const AppCard(
          margin: EdgeInsets.all(16),
          title: '루틴 성장',
          child: Text('운동을 저장하면 루틴별 성장과 훈련량, 수행률을 확인할 수 있어요.'));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      header(),
      Material(
          color: colors.surface,
          child: Row(children: [
            for (final (i, label) in ['성장', '훈련량', '수행률'].indexed)
              Expanded(
                  child: Semantics(
                      selected: i == mode,
                      child: InkWell(
                          onTap: () => setState(() => mode = i),
                          child: Container(
                              constraints: const BoxConstraints(minHeight: 52),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                  border: Border(
                                      bottom: BorderSide(
                                          color: mode == i
                                              ? colors.primary
                                              : Colors.transparent,
                                          width: 3))),
                              child: Text(label,
                                  style: bold.copyWith(
                                      color: mode == i
                                          ? colors.primary
                                          : colors.onSurfaceVariant)))))),
          ])),
      Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (!group.cycles &&
                group.run == null &&
                widget.book.candidates.isNotEmpty)
              Align(alignment: Alignment.centerLeft, child: button),
            if (group.cycles) ...cycleContent() else ...ordinary(),
            if (group.cycles ||
                group.run != null && widget.book.candidates.isNotEmpty)
              Align(alignment: Alignment.centerLeft, child: button),
          ])),
    ]);
  }

  Widget title({String? text, bool period = false}) {
    final keys = group.keys;
    final options = {for (final k in keys) k: group.forKey(k).last};
    final canPick = text == null && keys.length > 1;
    return Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          picker(
              text ?? options[key]!.exercise,
              canPick
                  ? () => choose(
                          '종목 선택',
                          {
                            for (final o in options.entries)
                              o.key:
                                  '${o.value.exercise}${o.value.perHand ? " · 한 손" : ""}'
                          },
                          key, (v) {
                        exercise = v;
                        phase = null;
                      })
                  : null,
              size: 20),
          if (period && group.cycles && cycle == 1)
            const Text('첫 사이클', style: small)
          else if (period)
            picker(
                '최근 ${group.cycles ? math.min(range, cycle) : range}${group.cycles ? "사이클" : "회"}',
                () => choose(
                    '비교 기간',
                    {
                      for (final i in [2, 3, 4, 6])
                        i: '최근 $i${group.cycles ? "사이클" : "회"}'
                    },
                    range,
                    (v) => range = v),
                color: colors.onSurfaceVariant,
                size: 14),
        ]);
  }

  Widget summary(String value, String detail, [String? change]) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 6),
        Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(value,
                  style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w800,
                      height: 1.3,
                      letterSpacing: -.6)),
              if (change != null)
                Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                    decoration: BoxDecoration(
                        color: colors.secondaryContainer,
                        borderRadius: BorderRadius.circular(8)),
                    child: Text(change,
                        style:
                            bold.copyWith(color: colors.onSecondaryContainer))),
            ]),
        const SizedBox(height: 4),
        Text(detail, style: small.copyWith(color: colors.onSurfaceVariant)),
        gap
      ]);
  Widget note(String message) => Container(
      decoration: BoxDecoration(
          color: colors.secondaryContainer,
          borderRadius: BorderRadius.circular(12)),
      padding: const EdgeInsets.all(12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.info_outline, size: 19, color: colors.onSecondaryContainer),
        const SizedBox(width: 8),
        Expanded(
            child: Text(message,
                style: small.copyWith(
                    color: colors.onSecondaryContainer,
                    fontWeight: FontWeight.w500)))
      ]));
  Widget card(List<Widget> children) => AppCard(
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: children));
  Widget table(String caption, List<String> labels, List<List<String>> rows,
      {int? selected}) {
    return card([
      Text(caption, style: Theme.of(context).textTheme.titleMedium),
      gap,
      for (final (i, r) in [labels, ...rows].indexed)
        InkWell(
            onTap: selected != null && i > 0
                ? () => setState(() => phase = i - 1)
                : null,
            child: Container(
                decoration: BoxDecoration(
                    color: selected == i - 1 ? colors.primaryContainer : null,
                    border: Border(
                        bottom: BorderSide(color: colors.outlineVariant))),
                padding:
                    const EdgeInsets.symmetric(horizontal: 3, vertical: 11),
                child: Row(children: [
                  for (final (j, col) in r.indexed)
                    Expanded(
                        flex: j == 0 ? 9 : 12,
                        child: Text(col,
                            textAlign:
                                j == 0 ? TextAlign.left : TextAlign.right,
                            style: i == 0
                                ? small.copyWith(color: colors.onSurfaceVariant)
                                : j == 2
                                    ? bold
                                    : small)),
                ]))),
    ]);
  }

  Widget ring(int done, int total, String unit) {
    final ratio = total > 0 ? done / total : null;
    return Column(children: [
      if (ratio != null)
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: SizedBox.square(
                dimension: 136,
                child: Stack(alignment: Alignment.center, children: [
                  Positioned.fill(
                      child: CircularProgressIndicator(
                          value: ratio.clamp(0, 1),
                          strokeWidth: 12,
                          color: colors.secondary,
                          backgroundColor: colors.secondaryContainer)),
                  Text('${(ratio * 100).round()}%',
                      style: const TextStyle(
                          fontSize: 28, fontWeight: FontWeight.bold)),
                ]))),
      Text(total == 0 ? '계획 정보 없음' : '$total$unit 중 $done$unit 달성',
          style: bold),
      gap
    ]);
  }

  List<Widget> cycleContent() {
    final attempts = List.generate(4, at);
    final records = attempts.nonNulls.toList();
    const labels = phaseLabels;
    final phases = records.length;
    if (mode == 1) {
      final volume = attempts.map((e) => e?.volume).toList();
      final minimum = attempts.map((e) => e?.minimum).toList();
      final total = volume.nonNulls.fold(0.0, (a, b) => a + b);
      return [
        card([
          title(),
          summary(phases == 0 ? '기록 대기' : '${progressNumber(total)} kg·회',
              '$cycle사이클 · 메인 세트 합계'),
          Text('실제 훈련량${minimum.any((e) => e != null) ? " · 점선은 계획 최소량" : ""}',
              style: small),
          RoutineChart(labels, [volume], 'kg·회',
              bars: true, recovery: true, minimum: minimum),
          note(volume[0] != null && volume[0]! > 0 && volume[2] != null
              ? '5+ 대비 1+ 훈련량 ${progressSigned(((volume[2]! / volume[0]! - 1) * 1000).round() / 10)}%. 주차마다 목표 반복이 달라 성장 판정에는 사용하지 않아요.'
              : '5+·3+·1+는 목표 반복이 달라요. 훈련량이 줄어도 근력 저하로 판단하지 않아요.'),
        ]),
        gap,
        table('주차별 훈련량', [
          '단계',
          '계획 최소',
          '실제 (kg·회)'
        ], [
          for (int i = 0; i < 4; i++)
            [labels[i], number(minimum[i]), number(volume[i])]
        ])
      ];
    }
    if (mode == 2) {
      final done = records.fold(0, (n, e) => n + e.achieved);
      final extra = records.fold(0, (n, e) => n + e.extra);
      return [
        card([
          title(),
          summary('$done세트', '$cycle사이클 · 연결된 $phases단계 기준'),
          ring(done, 3 * phases, '세트'),
          note('추가 반복 $extra회 · 다른 세트의 미달을 상쇄하지 않아요. 연결 전 주차는 계산에서 제외해요.')
        ]),
        gap,
        table('단계별 수행', [
          '단계',
          '달성 세트',
          '추가 반복'
        ], [
          for (final (i, r) in attempts.indexed)
            [
              labels[i],
              r == null ? '—' : '${r.achieved} / 3',
              r == null || i == 3 ? '—' : '+${r.extra}회'
            ]
        ])
      ];
    }
    final index = currentPhase;
    final comparison = group.compare(key, cycle, index);
    final previous = comparison?.before;
    final now = comparison?.now;
    final numbers = [
      for (int i = math.max(1, cycle - range + 1); i <= cycle; i++) i
    ];
    String description;
    if (comparison == null) {
      description = '이 종목의 ${labels[index]} 세트가 없어요. 기록을 연결하면 목표 달성 현황이 표시돼요.';
    } else if (previous == null) {
      description =
          '메인 ${comparison.current.achieved}/3세트 달성 · 추가 ${comparison.current.extra}회. 지난 사이클의 같은 단계 기록이 있어야 비교할 수 있어요.';
    } else if (comparison.mixed) {
      description = '중량과 반복 수가 반대로 변해 성장 판정을 보류해요.';
    } else if (!comparison.canAssess) {
      description = '세트 달성 여부와 체감 강도를 확인해 주세요. 수치 차이만 표시해요.';
    } else {
      final change = comparison.kg;
      final sameGain = change > 0 &&
          [0, 1, 2].every((i) {
            final pair = group.compare(key, cycle, i);
            return pair != null &&
                pair.canAssess &&
                pair.reps == 0 &&
                pair.kg == change;
          });
      description = sameGain
          ? '세 단계 모두 지난 사이클과 같은 횟수로 ${number(change)}kg 더 무겁게 들었어요.'
          : comparison.reps == 0
              ? change == 0
                  ? '같은 무게로 같은 횟수를 수행했어요.'
                  : '지난 사이클과 같은 ${comparison.now.actual}회를 ${number(change.abs())}kg 더 ${change > 0 ? "무겁게" : "가볍게"} 들었어요.'
              : change == 0
                  ? '같은 중량에서 반복 수가 ${comparison.reps.abs()}회 ${comparison.reps > 0 ? "늘었어요" : "줄었어요"}.'
                  : '같은 단계의 마지막 메인 세트를 비교했어요. 디로드는 제외했어요.';
    }
    String result(int c, int p) {
      final s = group.at(key, c, p)?.sets.last;
      return s == null ? '—' : '${number(s.weight)}kg × ${s.actual}';
    }

    return [
      card([
        title(period: true),
        summary(
            now == null ? '기록 대기' : '${number(now.weight)}kg × ${now.actual}회',
            previous == null
                ? '$cycle사이클 · ${labels[index]} 세트'
                : '지난 ${labels[index]} 세트　${number(previous.weight)}kg × ${previous.actual}회',
            previous == null
                ? null
                : [
                    if (comparison!.kg != 0)
                      '${progressSigned(comparison.kg)}kg',
                    if (comparison.reps != 0)
                      '${progressSigned(comparison.reps)}회',
                    if (comparison.kg == 0 && comparison.reps == 0) '동일'
                  ].join(' · ')),
        Row(children: [
          for (int i = 0; i < 3; i++)
            Expanded(
                child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Semantics(
                        selected: index == i,
                        button: true,
                        child: InkWell(
                            onTap: () => setState(() => phase = i),
                            child: Container(
                                constraints:
                                    const BoxConstraints(minHeight: 42),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 3, vertical: 6),
                                decoration: BoxDecoration(
                                    color: index == i
                                        ? phaseColors[i].withValues(alpha: .12)
                                        : null,
                                    border: Border.all(
                                        color: index == i
                                            ? phaseColors[i]
                                            : colors.outlineVariant),
                                    borderRadius: BorderRadius.circular(10)),
                                child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(Icons.circle,
                                          size: 10, color: phaseColors[i]),
                                      const SizedBox(width: 4),
                                      Flexible(
                                          child: Text(
                                              MediaQuery.textScalerOf(context)
                                                          .scale(15) >
                                                      18
                                                  ? labels[i]
                                                  : '${labels[i]} 세트',
                                              style: small,
                                              textAlign: TextAlign.center))
                                    ]))))))
        ]),
        RoutineChart([
          for (final n in numbers) '$n사이클'
        ], [
          for (int i = 0; i < 3; i++)
            [for (final c in numbers) group.at(key, c, i)?.sets.last.weight]
        ], 'kg', selection: index),
        const Text('마지막 세트 중량 (kg)', style: small),
        gap,
        note(description),
        if (comparison?.mixed == true) ...[gap, estimate(comparison!)],
      ]),
      gap,
      table(
          cycle == 1 ? '첫 사이클 수행' : '같은 단계 비교',
          ['단계', cycle == 1 ? '달성 세트' : '${cycle - 1}사이클', '$cycle사이클'],
          [
            for (int i = 0; i < 3; i++)
              [
                labels[i],
                cycle == 1
                    ? (at(i) == null ? '—' : '${at(i)!.achieved} / 3')
                    : result(cycle - 1, i),
                result(cycle, i)
              ]
          ],
          selected: index),
      if (at(3) != null) ...[
        gap,
        card([
          Row(children: [
            Icon(Icons.nights_stay_outlined, color: colors.primary),
            const SizedBox(width: 10),
            const Expanded(child: Text('4주차는 디로드예요', style: bold)),
          ]),
          const SizedBox(height: 8),
          const Text('회복을 위해 훈련량을 줄이는 주예요. 디로드 기록은 수행률과 훈련량에만 포함해요.',
              style: small),
          Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => mode = 1),
                label: const Text('훈련량 확인', style: bold),
                icon: const Icon(Icons.chevron_right),
                iconAlignment: IconAlignment.end,
              )),
        ])
      ],
    ];
  }

  String number(num? n) => n == null ? '—' : progressNumber(n);
  Widget estimate(CycleComparison c) {
    final a = CycleComparison.estimate(c.before!),
        b = CycleComparison.estimate(c.now);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('추정 1RM · 참고용', style: bold),
      Text(
          '지난 ${a == null ? "보류" : "${number(a)}kg"} → 이번 ${b == null ? "보류" : "${number(b)}kg"}'),
      const Text('실제 2~10회, 체감 강도 9~10인 성공 세트만 Epley 식으로 추정해요. 실측 최대 중량과 달라요.',
          style: small),
    ]);
  }

  List<Widget> ordinary() {
    final historical = groups
        .any((g) => g.run != null && g.run!.start.compareTo(group.latest) > 0);
    final end = historical ? group.latest : widget.end;
    final weeks = TrainingWeek.recent(group, end, 4);
    final rows = weeks.expand((w) => w.entries).toList();
    final labels = [for (final w in weeks) progressDay(dayKey(w.start))];
    final mixed = group.mixed, habit = group.habit;
    final cardio = group.entries.every((e) => e.cardio);
    final weighted = group.entries.any((e) => e.weighted);
    if (mode == 2) {
      final scheduled = weeks.fold(0, (n, w) => n + (w.scheduled ?? 0));
      final done =
          weeks.fold(0, (n, w) => n + math.min(w.days, w.scheduled ?? 0));
      final days = weeks.fold(0, (n, w) => n + w.days);
      return [
        card([
          title(text: '계획 참여율'),
          summary('$days일', '${weeks.length}주 · ${progressDay(end)}까지'),
          ring(done, scheduled, '회'),
          note('같은 날은 한 번만 세요. 이번 주는 오늘까지의 계획을 기준으로 하고 추가 참여는 주간 목표까지만 반영해요.')
        ]),
        gap,
        table('주별 참여', [
          '시작일',
          '참여',
          '예정'
        ], [
          for (final (i, w) in weeks.indexed)
            [
              labels[i],
              '${w.days}일',
              w.scheduled == null ? '—' : '${w.scheduled}회'
            ]
        ])
      ];
    }
    if (mode == 1 || habit || mixed) {
      final participation = habit && mode == 0;
      final mixedGrowth = mixed && mode == 0;
      final (titleText, unit, metric) = switch (group.program) {
        _ when participation => (
            '참여 일수',
            '일',
            (TrainingWeek w) => w.days.toDouble()
          ),
        'beginner_diet' when mixedGrowth => (
            '근력 운동 일수',
            '일',
            (TrainingWeek w) => w.entries
                .where((e) => !e.cardio && e.sets.isNotEmpty)
                .map((e) => e.date)
                .toSet()
                .length
                .toDouble()
          ),
        _ when mixedGrowth || habit => (
            '근력 세트',
            '세트',
            (TrainingWeek w) => w.sets.toDouble()
          ),
        _ when mixed || cardio => (
            '유산소 시간',
            '분',
            (TrainingWeek w) => w.minutes
          ),
        _ when weighted => ('웨이트 훈련량', 'kg·회', (TrainingWeek w) => w.volume),
        _ => ('맨몸 반복', '회', (TrainingWeek w) => w.reps.toDouble()),
      };
      final points = <double?>[
        for (final w in weeks) w.entries.isEmpty ? null : metric(w)
      ];
      final total = points.nonNulls.fold(0.0, (n, v) => n + v);
      return [
        card([
          title(text: titleText),
          summary(points.nonNulls.isEmpty ? '기록 대기' : '${number(total)} $unit',
              '최근 ${weeks.length}주 · ${progressDay(end)}까지'),
          RoutineChart(labels, [points], unit, bars: true),
          note(participation
              ? '운동한 날을 한 번씩 세요. 같은 참여 횟수를 유지해도 목표를 달성할 수 있어요.'
              : '운동량을 주별로 합산했어요. 진행 중인 주와 미기록 주는 성장 판정에서 제외해요.')
        ]),
        gap,
        table('주간 기록', [
          '시작일',
          if (mixedGrowth)
            '걷기 (분)'
          else if (mixed)
            '근력 (kg·회)'
          else if (participation)
            '근력 세트'
          else
            '참여 일수',
          unit
        ], [
          for (final (i, w) in weeks.indexed)
            [
              labels[i],
              w.entries.isEmpty
                  ? '—'
                  : mixedGrowth
                      ? number(w.minutes)
                      : mixed
                          ? number(w.volume)
                          : participation
                              ? '${w.sets}세트'
                              : '${w.days}일',
              number(points[i])
            ]
        ]),
        if (mixed && mode == 0 && rows.isNotEmpty) ...[gap, ...performance()]
      ];
    }
    return performance();
  }

  List<Widget> performance() {
    final result = group.series(key);
    final points =
        result.points.reversed.take(range).toList().reversed.toList();
    final current = points.lastOrNull?.$2;
    final prior = points.length >= 2 ? points[points.length - 2].$2 : null;
    final data = group.forKey(key).last;
    final unit = result.unit;
    final comparable = current != null && prior != null;
    final delta = comparable ? current - prior : null;
    return [
      card([
        title(period: true),
        summary(
            current == null ? '비교 대기' : '${number(current)} $unit',
            result.condition,
            delta == null
                ? null
                : delta == 0
                    ? '유지'
                    : '${progressSigned(delta)}$unit'),
        RoutineChart([
          for (final p in points) progressDay(p.$1)
        ], [
          [for (final p in points) p.$2]
        ], unit, steps: unit == 'kg'),
        note(data.recovery
            ? '최근 회복 회차는 성장 비교에서 제외했어요.'
            : current == null
                ? '같은 중량으로 목표를 완수한 기록과 세트별 처방이 필요해요.'
                : prior == null
                    ? '같은 조건의 기록이 한 번 더 필요해요.'
                    : data.cardio && unit == '분'
                        ? '같은 거리에서 걸린 시간을 비교해요. 짧을수록 빨라졌어요.'
                        : data.kind.name == 'assisted'
                            ? '같은 횟수에서 보조 중량이 줄었는지 확인하세요.'
                            : '같은 종목과 조건의 직전 기록을 기준으로 표시해요.'),
      ]),
      gap,
      table('회차별 기록', [
        '날짜',
        '기록',
        '변화'
      ], [
        for (int i = points.length - 1; i >= 0; i--)
          [
            progressDay(points[i].$1),
            points[i].$2 == null ? '비교 보류' : '${number(points[i].$2)}$unit',
            i == 0 || points[i - 1].$2 == null || points[i].$2 == null
                ? '—'
                : '${progressSigned(points[i].$2! - points[i - 1].$2!)}$unit'
          ]
      ]),
      if (!data.cardio) ...[
        gap,
        card([
          const Text('최근 실제 수행', style: bold),
          Text('${data.date} · ${data.name}', style: small),
          for (final s in data.sets)
            Text(
                '${s.number}세트　${s.weight == null || s.weight == 0 ? "" : "${number(s.weight)}kg × "}${s.actual}${unit == "초" ? "초" : "회"}${s.failed ? " · 미달" : ""}',
                style: small)
        ])
      ]
    ];
  }
}
