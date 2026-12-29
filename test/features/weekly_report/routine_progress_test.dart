import 'package:gains_and_guide/features/nutrition/application/energy_budget_providers.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/nutrition/domain/daily_energy.dart';
import 'package:gains_and_guide/features/nutrition/domain/energy_budget.dart';
import 'package:gains_and_guide/features/weekly_report/application/workout_progress_providers.dart';
import 'package:gains_and_guide/features/weekly_report/domain/cardio_progress.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/weekly_report/application/routine_progress_provider.dart';
import 'package:gains_and_guide/features/weekly_report/presentation/workout_progress_screen.dart';
import 'package:gains_and_guide/features/routine/domain/beginner_program_catalog.dart';
import 'package:gains_and_guide/features/routine/domain/program_recommendations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:gains_and_guide/features/routine/domain/calendar_exercise_details.dart';
import 'package:gains_and_guide/features/routine/domain/routine_run.dart';
import 'package:gains_and_guide/features/routine/domain/routine.dart';
import 'package:gains_and_guide/features/routine/data/routine_repository.dart';
import 'package:gains_and_guide/features/workout_review/domain/session_review.dart';
import 'package:gains_and_guide/features/workout_review/domain/session_review_generator.dart';
import 'package:gains_and_guide/features/weekly_report/data/routine_progress_repository.dart';
import 'package:gains_and_guide/features/weekly_report/domain/routine_progress.dart';
import 'package:gains_and_guide/features/weekly_report/presentation/widgets/routine_progress_panel.dart';
import 'package:gains_and_guide/features/weekly_report/presentation/widgets/cardio_progress_panel.dart';

const run =
    RoutineRun('a', 'stronglifts', 'Stronglifts 5×5', '2026-11-09', [1, 3, 5]);
TrainingEntry entry(int index, {RoutineRun? program, bool mixed = false}) {
  final phase = index % 4;
  final goal = phaseGoals[phase];
  final top = [75.0, 80.0, 82.5, 52.5, 77.5, 82.5, 85.0, 55.0][index];
  final weights = program != null
      ? [top, top, top]
      : phase == 2
          ? [top - 17.5, top - 7.5, top]
          : [top - 20, top - 10, top];
  final extra = [2, 2, 1, 0][phase];
  final exercise = Exercise.initial(
          id: 'bench', name: '벤치프레스', sets: 3, reps: 5, weight: top)
      .copyWith(
          run: program,
          setStatus: [true, true, true],
          setReps: goal,
          setWeights: weights,
          calendarDetails: program == null
              ? CalendarExerciseDetails(
                  sourceKey: 'test', rawText: '', plannedWeights: weights)
              : null,
          setActualReps: [goal[0], goal[1], goal[2] + (mixed ? 1 : extra)],
          setRpe: [7, 8, 9]);
  final review = SessionReviewGenerator.generate(
      date: dayKey(DateTime.utc(2026, 11, 10 + 7 * index)),
      exercises: [Exercise.fromJson(exercise.toJson())],
      isDeloadSession: phase == 3);
  final restored = SessionReview.fromJson(review.toJson());
  return TrainingEntry.fromReview(restored, restored.exercises.single);
}

ProgressBook demo({bool mixed = false}) {
  final items = List.generate(8, (i) => entry(i, mixed: mixed && i == 4));
  return ProgressBook.build(items, [
    for (final (i, e) in items.indexed)
      CycleLink(e.source, 'cycle', i ~/ 4 + 1, i % 4, 1)
  ]);
}

List<SessionReview> mixedReviews() {
  final program =
      beginnerPrograms().firstWhere((p) => p.id == 'beginner_mixed');
  final enrollment =
      RoutineRun('mixed', program.id, program.title, '2026-12-21', [1, 3, 5]);
  return [
    for (final day in [1, 3])
      SessionReviewGenerator.generate(
        date: '2026-12-${20 + day}',
        exercises: [
          for (final e in program.weeklyExercises[day]!)
            e.copyWith(
                run: enrollment,
                setWeights: List.filled(e.sets, e.isBodyweight ? 0.0 : 10.0),
                setStatus: List.filled(e.sets, true))
        ],
      ),
  ];
}

ProgressBook mixedBook() => ProgressBook.build(
    trainingHistory(reviews: mixedReviews(), rows: [], owner: 'a'), []);

void main() {
  test('혼합 루틴은 근력 종목과 근력 예정일만 성장에 포함한다', () {
    final group = mixedBook().groups.single;
    expect(
        group.entries.map((e) => e.name), ['고블릿 스쿼트', '덤벨 벤트오버 로우', '무릎 푸시업']);
    expect(group.latest, '2026-12-21');
    final week = TrainingWeek.recent(group, '2026-12-25', 1).single;
    expect(week.days, 1);
    expect(week.scheduled, 2);
    expect(week.sets, 3);
    expect(week.volume, 200);
    expect(
        trainingHistory(reviews: [
          mixedReviews().last
        ], rows: [
          {
            'user_id': 'a',
            'date': '2026-12-23',
            'name': '빠르게 걷기',
            'sets': 1,
            'reps': 20,
            'is_cardio': 1
          }
        ], owner: 'a'),
        isEmpty);
  });

  test('심폐 지구력은 세트별 기록을 우선하고 평가에만 남은 유산소도 표시한다', () {
    final history = cardioHistory([
      for (final minutes in [5.0, 10.0])
        CardioMeasurement(
            key: '$minutes',
            date: '2026-12-21',
            activity: '걷기',
            minutes: minutes),
    ], mixedReviews());
    expect(history, hasLength(3));
    expect(history.first.activity, '빠르게 걷기');
    expect(history.first.reviewOnly, isTrue);
    expect(history.fold(0.0, (sum, m) => sum + m.minutes!), 35);
  });
  test(
      'compares matching stages, first cycle waits and deload is never a performance',
      () {
    final group = demo().groups.single, key = group.keys.first;
    expect(group.compare(key, 1, 0)!.prior, isNull);
    expect(group.compare(key, 2, 3), isNull);
    final comparison = group.compare(key, 2, 0)!;
    expect(comparison.kg, 2.5);
    expect(comparison.canAssess, isTrue);
    expect(comparison.current.volume, 1167.5);
    expect(comparison.current.minimum, 1012.5);
    expect(group.at(key, 2, 1)!.volume, 817.5);
    expect(group.at(key, 2, 2)!.volume, 740);
    expect(comparison.current.extra, 2);
    expect(group.at(key, 2, 3)!.extra, 0);
    expect(group.at(key, 1, 1)!.achieved, 3);
  });
  test('mixed performance is never classified by weight or estimate alone', () {
    final g = demo(mixed: true).groups.single;
    final c = g.compare(g.keys.first, 2, 0)!;
    expect(c.mixed, isTrue);
    expect(c.canAssess, isFalse);
    expect(CycleComparison.estimate(c.now), closeTo(93, 0.001));
    for (final r in [null, 6, 8]) {
      expect(
          CycleComparison.estimate(RecordedExerciseSet(3, 6, 77.5, r)), isNull);
    }
    for (final n in [1, 11]) {
      expect(CycleComparison.estimate(RecordedExerciseSet(3, n, 77.5, 10)),
          isNull);
    }
  });
  test('program re-enrolment keeps archived runs and counts elapsed days', () {
    const b = RoutineRun(
        'b', 'stronglifts', 'Stronglifts 5×5', '2026-12-07', [1, 3, 5]);
    final book =
        ProgressBook.build([entry(0, program: run), entry(4, program: b)], []);
    expect(book.groups.map((g) => g.id), ['b', 'a']);
    final g = book.groups.first;
    expect(g.series(g.keys.first).points.single.$2, 77.5);
    expect(TrainingWeek.recent(g, '2026-12-09', 4).single.scheduled, 2);
  });
  test('calendar history filters owner and never duplicates a reviewed day',
      () {
    final rows = [
      for (int i = 1; i <= 3; i++)
        {
          'date': '2026-12-08',
          'name': '벤치프레스',
          'weight': 70,
          'sets': i,
          'reps': 5,
          'user_id': 'a'
        },
      {
        'date': '2026-12-09',
        'name': 'other',
        'user_id': 'b',
        'sets': 1,
        'reps': 5
      }
    ];
    final list = trainingHistory(reviews: [], rows: rows, owner: 'a');
    expect(list.single.volume, 1050);
    expect(list.single.starts, [1]);
    expect(list.single.attach(CycleLink(list.single.source, 'x', 1, 0, 2)),
        isNull);
    final review =
        SessionReviewGenerator.generate(date: '2026-12-08', exercises: [
      Exercise.initial(id: 'bench', name: '벤치프레스', sets: 1, reps: 5, weight: 80)
          .copyWith(setStatus: [true])
    ]);
    expect(
        trainingHistory(reviews: [review], rows: rows, owner: 'a')
            .single
            .volume,
        400);
  });
  test('구형 리뷰에 세트가 없거나 종목이 빠지면 실제 기록으로 보완한다', () {
    const date = '2026-12-07';
    final json = SessionReviewGenerator.generate(date: date, exercises: [
      Exercise.initial(id: 'squat', name: '백 스쿼트', sets: 3, reps: 5, weight: 80)
          .copyWith(setStatus: [true, true, true])
    ]).toJson();
    (json['exercises'] as List).single.remove('setDetails');
    final review = SessionReview.fromJson(json);
    final rows = [
      for (final name in ['백 스쿼트', '벤치프레스'])
        for (int i = 1; i <= 3; i++)
          {
            'date': date,
            'name': name,
            'weight': 90,
            'sets': i,
            'reps': 5,
            'user_id': 'a'
          }
    ];
    final entries = trainingHistory(reviews: [review], rows: rows, owner: 'a');
    expect(entries, hasLength(2));
    expect(entries.singleWhere((e) => e.id == 'squat').volume, 1350);
    expect(ProgressBook.build(entries, []).candidates, hasLength(2));
    expect(trainingHistory(reviews: [review], rows: [], owner: 'a').single.sets,
        isEmpty);
  });
  test('legacy preset identifiers survive even before run stamps existed', () {
    for (final p in [...beginnerPrograms(), ...additionalWeeklyPrograms()]) {
      final e = p.weeklyExercises.values
          .expand((day) => day)
          .where((exercise) => !exercise.isCardio)
          .firstOrNull;
      if (e == null) continue;
      final review = SessionReviewGenerator.generate(
          date: '2026-12-08',
          exercises: [e.copyWith(setStatus: List.filled(e.sets, true))]);
      final book = ProgressBook.build(
          trainingHistory(reviews: [review], rows: [], owner: 'a'), []);
      expect(book.groups.single.program, p.id);
    }
  });

  testWidgets(
      'report opens routine data and renders all three pages at phone width',
      (tester) async {
    tester.view.physicalSize = const Size(360, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
        overrides: [
          userIdentityProvider.overrideWithValue(const TokenUserIdentity('a')),
          onboardingProfileProvider.overrideWith((_) async => null),
          routineProgressProvider.overrideWith((_, end) async => demo()),
        ],
        child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: WorkoutProgressScreen(through: DateTime(2026, 12, 29)))));
    await tester.pumpAndSettle();
    expect(find.text('5/3/1'), findsOneWidget);
    for (final tab in ['훈련량', '수행률', '성장']) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(find.text('85kg × 2회'), findsOneWidget);
  });
  test(
      'SQLite run survives template reload, cycle edits are scoped and reversible',
      () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final db = await openDatabase(inMemoryDatabasePath);
    addTearDown(db.close);
    final helper = DatabaseHelper.forTesting(db);
    await db.execute(
        'CREATE TABLE routine(_id INTEGER PRIMARY KEY,name TEXT,description TEXT,created_at TEXT,custom_weekdays TEXT)');
    await db.execute(
        'CREATE TABLE routine_exercises(routine_id INTEGER,exercise_id TEXT,name TEXT,sets INTEGER,reps INTEGER,weight REAL,sort_order INTEGER,is_bodyweight INTEGER,is_cardio INTEGER)');
    await db.execute(
        'CREATE TABLE weekly_schedule(_id INTEGER PRIMARY KEY,routine_id INTEGER,weekday INTEGER)');
    final repo = RoutineRepository(helper);
    final ex = Exercise.initial(
            id: 's1_a', name: '백 스쿼트', sets: 5, reps: 5, weight: 60)
        .copyWith(run: run);
    await repo.replaceWeeklyProgram([
      Routine(
          name: 'A',
          description: '',
          createdAt: run.start,
          exercises: [ex],
          assignedWeekdays: [1])
    ]);
    expect(
        (await repo.getWeeklyProgram())[1]!.first.run!.encode(), run.encode());
    final store = CycleRepository(helper, 'me');
    final item = entry(0);
    await store.save(item, CycleLink(item.source, 'cycle', 1, 0, 1));
    expect((await CycleRepository(helper, 'me').load()).single.source,
        item.source);
    expect(await CycleRepository(helper, 'someone else').load(), isEmpty);
    await expectLater(
        store.save(entry(1), CycleLink(entry(1).source, 'cycle', 1, 0, 1)),
        throwsA(isA<DatabaseException>()));
    expect((await store.load()).single.source, item.source);
    await store.save(item, null);
    expect(await store.load(), isEmpty);
  });

  const capture = bool.fromEnvironment('REPORT_CAPTURE');
  testWidgets('three tabs, stage selector, first cycle and narrow layout',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 1280));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    if (capture) {
      for (final f in {
        'Korean': 'C:/Windows/Fonts/malgun.ttf',
        'MaterialIcons':
            'D:/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'
      }.entries) {
        await (FontLoader(f.key)
              ..addFont(Future.value(
                  ByteData.sublistView(File(f.value).readAsBytesSync()))))
            .load();
      }
    }
    final key = GlobalKey();
    Future<void> save(String name) async {
      expect(tester.takeException(), isNull);
      if (!capture) return;
      await tester.runAsync(() async {
        final image = await (key.currentContext!.findRenderObject()!
                as RenderRepaintBoundary)
            .toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory('outputs/routine-progress').create(recursive: true);
        await File('outputs/routine-progress/app-$name.png')
            .writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    }

    final theme = AppTheme.lightTheme;
    Future<void> show(ProgressBook book, {double scale = 1}) async {
      await tester.pumpWidget(MaterialApp(
          theme: capture
              ? theme.copyWith(
                  textTheme: theme.textTheme.apply(fontFamily: 'Korean'))
              : theme,
          home: MediaQuery(
              data: MediaQueryData(
                  size: scale == 1
                      ? const Size(390, 1280)
                      : const Size(320, 1280),
                  textScaler: TextScaler.linear(scale)),
              child: RepaintBoundary(
                  key: key,
                  child: Scaffold(
                      appBar: AppBar(
                          title: const Text('운동 리포트',
                              style: TextStyle(
                                  fontFamily: capture ? 'Korean' : null,
                                  color: Colors.white)),
                          backgroundColor: AppTheme.navy),
                      body: SingleChildScrollView(
                          child: RoutineProgressPanel(
                              key: ValueKey(book),
                              book: book,
                              end: '2026-12-29',
                              onLink: (_) async => true)))))));
      await tester.pumpAndSettle();
    }

    Future<void> tap(String text) async {
      final finder = find.text(text).last;
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      expect(finder.hitTestable(), findsOneWidget);
      await tester.tap(finder);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    Future<void> report({double scale = 1}) async {
      final now = DateTime(2026, 12, 29, 16);
      await tester.pumpWidget(ProviderScope(
          key: ValueKey(scale),
          overrides: [
            userIdentityProvider
                .overrideWithValue(const TokenUserIdentity('a')),
            onboardingProfileProvider.overrideWith((_) async => null),
            routineProgressProvider.overrideWith((_, __) async => demo()),
            cardioReportProvider
                .overrideWith((_, __) async => const CardioReportData([
                      CardioMeasurement(
                          key: 'b',
                          date: '2026-12-29',
                          activity: '걷기',
                          course: '호수공원',
                          minutes: 30,
                          distance: 2.8,
                          rpe: 5),
                      CardioMeasurement(
                          key: 'a',
                          date: '2026-12-22',
                          activity: '걷기',
                          course: '호수공원',
                          minutes: 30,
                          distance: 2.5,
                          rpe: 5),
                    ], [])),
            selectedDiaryDateProvider.overrideWith((_) => now),
            diaryClockProvider.overrideWithValue(() => now),
            energyBudgetProvider.overrideWith((_, day) async => EnergyBudget(
                date: day,
                isToday: true,
                settings: const EnergyBudgetSettings(),
                bmrFullDayKcal: 1600,
                totalBurnFullDayKcal: 2360,
                totalBurnSoFarKcal: 1750,
                intakeKcal: 1480,
                intakeEntryCount: 2,
                lifeActivityKcal: 410,
                exerciseKcal: 350)),
            dayHealthProvider.overrideWith((_, date) async => (
                  DiaryEnergyWindow.forDate(DateTime.parse(date), now: now),
                  const DiaryHealthDay(steps: 6800, stepsPermission: true)
                )),
            bodyCompositionProvider.overrideWith((_, date) async => null),
            foodEntriesProvider.overrideWith((_, date) async => []),
          ],
          child: MaterialApp(
              theme: capture
                  ? theme.copyWith(
                      textTheme: theme.textTheme.apply(fontFamily: 'Korean'))
                  : theme,
              builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: RepaintBoundary(key: key, child: child)),
              home: const WorkoutProgressScreen())));
      await tester.pumpAndSettle();
      Future<void> switchTo(String label) async {
        final chip = find.widgetWithText(
            ChoiceChip, scale == 1 ? label : label.replaceFirst(' ', '\n'));
        await tester.tap(chip);
        await tester.pumpAndSettle();
        expect(tester.widget<ChoiceChip>(chip).selected, isTrue);
        expect(find.byTooltip('기록 새로고침'), findsOneWidget);
        expect(find.byTooltip('주간 운동 평가'), findsNothing);
        expect(find.textContaining('총볼륨'), findsNothing);
        expect(tester.takeException(), isNull);
      }

      final suffix = scale == 1 ? '' : '-narrow';
      await save('reports-growth$suffix');
      await tap('훈련량');
      await switchTo('심폐 지구력');
      expect(find.text('2.8 km'), findsOneWidget);
      await save('reports-cardio$suffix');
      await tap('2026-12-29 · 걷기');
      await save('cardio-picker$suffix');
      await tap('2026-12-22 · 30 분');
      expect(find.text('2.5 km'), findsOneWidget);
      await switchTo('소모 열량');
      expect(find.text('하루 걸음'), findsOneWidget);
      await save('reports-energy$suffix');
      await switchTo('루틴 성장');
      expect(find.text('주차별 훈련량'), findsOneWidget);
    }

    Future<void> cardioExample({double scale = 1, bool dark = false}) async {
      final colors = dark ? AppTheme.darkTheme : theme;
      final data = CardioReportData([
        const CardioMeasurement(
            key: 'walk',
            date: '2026-12-16',
            activity: 'Zone 2 걷기 (선택)',
            minutes: 45),
        for (var i = 0; i < 4; i++)
          CardioMeasurement(
              key: 'run$i',
              date: '2026-12-15',
              activity: '러닝',
              minutes: 35,
              rpe: i == 3 ? null : 5),
        for (final (i, minutes) in [80.0, 60.0, 95.0, 85.0].indexed)
          CardioMeasurement(
              key: 'baseline$i',
              date: dayKey(DateTime.utc(2026, 12, 7 - 7 * i)),
              activity: '자전거',
              minutes: minutes,
              rpe: 5)
      ], [
        WorkoutActivityWeek(DateTime(2026, 12, 14), 185)
      ]);
      double? manual;
      await tester.pumpWidget(MaterialApp(
        theme: capture
            ? colors.copyWith(
                textTheme: colors.textTheme.apply(fontFamily: 'Korean'))
            : colors,
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: RepaintBoundary(key: key, child: child)),
        home: Scaffold(
            body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: CardioProgressPanel(
                    data: data,
                    end: '2026-12-17',
                    onSaveLine: (value) async {
                      manual = value;
                    },
                    onEdit: (_) async {}))),
      ));
      await tester.pumpAndSettle();
      expect(find.text('525'), findsNWidgets(2));
      expect(find.text('3/5회 반영'), findsOneWidget);
      expect(find.text('45 분'), findsOneWidget);
      await save(dark ? 'load-dark' : 'load');
      await tap('휴식 기준선  520');
      await tester.enterText(find.byType(TextFormField), '0');
      await tap('저장');
      expect(find.text('양수를 입력하세요.'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), '750');
      await tap('저장');
      expect(manual, 750);
    }

    await cardioExample();
    await tester.binding.setSurfaceSize(const Size(320, 1280));
    await cardioExample(scale: 1.5, dark: true);
    await tester.binding.setSurfaceSize(const Size(390, 1280));
    await report();
    await tester.binding.setSurfaceSize(const Size(320, 1280));
    await report(scale: 1.5);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.binding.setSurfaceSize(const Size(390, 1280));
    await show(demo());
    expect(find.textContaining('세 단계 모두'), findsOneWidget);
    await save('growth');
    await show(demo(mixed: true));
    await tap('5+ 세트');
    expect(find.text('추정 1RM · 참고용'), findsOneWidget);
    await save('estimate');
    await show(demo());
    await tap('훈련량 확인');
    expect(find.textContaining('-36.6%'), findsOneWidget);
    await save('volume');
    await tap('수행률');
    await save('rate');
    await tap('성장');
    await tap('2사이클 · 4주차');
    await tap('1사이클');
    expect(find.text('첫 사이클 수행'), findsOneWidget);
    await save('first');
    await tap('5/3/1 기록 연결·수정');
    await save('link');
    await tap('연결 저장');
    await tester.binding.setSurfaceSize(const Size(320, 1280));
    await show(demo(), scale: 1.5);
    await save('narrow');
    await tap('훈련량');
    await tap('수행률');
    await show(ProgressBook.build(
        [entry(0, program: run), entry(4, program: run)], []));
    await save('ordinary');
    await tap('훈련량');
    await tap('수행률');
    await show(mixedBook(), scale: 1.5);
    expect(find.text('근력 세트'), findsOneWidget);
    expect(find.text('걷기 (분)'), findsNothing);
    await save('mixed-strength');
    await tap('훈련량');
    expect(find.text('유산소 시간'), findsNothing);
    expect(find.text('웨이트 훈련량'), findsOneWidget);
    await save('mixed-volume');
  });
}
