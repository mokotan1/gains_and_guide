import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/presentation/app_card.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/data/exercise_name_ko.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/core/workout_provider.dart';
import 'package:gains_and_guide/features/calendar_import/application/calendar_import_providers.dart';
import 'package:gains_and_guide/features/calendar_import/data/device_calendar_repository.dart';
import 'package:gains_and_guide/features/calendar_import/data/calendar_alias_repository.dart';
import 'package:gains_and_guide/features/calendar_import/domain/calendar_catalog_matcher.dart';
import 'package:gains_and_guide/features/calendar_import/domain/calendar_event_parser.dart';
import 'package:gains_and_guide/features/calendar_import/domain/device_calendar.dart';
import 'package:gains_and_guide/features/calendar_import/presentation/calendar_import_screen.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/routine/data/routine_repository.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../mocks/fake_deload_service.dart';
import '../../../mocks/fake_workout_service.dart';

final _account = StateProvider((_) => const TokenUserIdentity('calendar-a'));

class _DeviceCalendars extends DeviceCalendarRepository {
  bool permission = true;
  bool requestResult = true;
  int permissionChecks = 0;
  int permissionRequests = 0;
  int calendarQueries = 0;
  int settingsOpens = 0;
  Object? settingsError;
  List<DeviceCalendarEvent> events = [];
  final requestedSources = <String>[];
  final requestedRanges = <(DateTime, DateTime)>[];
  Future<List<DeviceCalendarEvent>> Function()? respond;

  @override
  Future<bool> hasPermission() async {
    permissionChecks++;
    return permission;
  }

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    permission = requestResult;
    return permission;
  }

  @override
  Future<List<DeviceCalendarSource>> listCalendars() async {
    calendarQueries++;
    return const [
      DeviceCalendarSource(id: '10', name: '삼성 운동', isVisible: true),
      DeviceCalendarSource(
        id: '20',
        name: '구글 운동',
        accountName: 'athlete@example.com',
        isVisible: false,
      ),
    ];
  }

  @override
  Future<List<DeviceCalendarEvent>> listEvents({
    required String calendarId,
    required DateTime start,
    required DateTime endExclusive,
  }) {
    requestedSources.add(calendarId);
    requestedRanges.add((start, endExclusive));
    return respond?.call() ?? Future.value(events);
  }

  @override
  Future<void> openSettings() async {
    settingsOpens++;
    if (settingsError != null) throw settingsError!;
  }
}

class _CapturedImport {
  final Map<String, List<Exercise>> plans;
  final Map<String, List<Exercise>> completed;
  final Map<String, String?> expected;

  _CapturedImport(
      Map<String, List<Exercise>> plans, Map<String, String?> expected,
      [Map<String, List<Exercise>> completed = const {}])
      : plans = {
          for (final entry in plans.entries) entry.key: List.of(entry.value),
        },
        completed = {
          for (final entry in completed.entries) entry.key: List.of(entry.value)
        },
        expected = Map.of(expected);
}

class _ImportNotifier extends WorkoutNotifier {
  final imports = <_CapturedImport>[];
  final RoutineRepository? writer;

  _ImportNotifier([this.writer])
      : super(FakeWorkoutService(), FakeDeloadService(),
            const TokenUserIdentity('calendar-a'));

  @override
  Future<int> importCalendarDayPlans(Map<String, List<Exercise>> plans,
      {required Map<String, String?> expectedPlans}) async {
    imports.add(_CapturedImport(plans, expectedPlans));
    return plans.length;
  }

  @override
  Future<int> importCalendarWorkouts(Map<String, List<Exercise>> planned,
      Map<String, List<Exercise>> completed,
      {required Map<String, String?> expectedPlans}) async {
    imports.add(_CapturedImport(planned, expectedPlans, completed));
    if (writer == null) return {...planned.keys, ...completed.keys}.length;
    return writer!.importCalendarWorkouts('calendar-a', planned, completed,
        expectedPlans: expectedPlans);
  }
}

class _Aliases extends CalendarAliasRepository {
  _Aliases() : super(DatabaseHelper.instance);
  final owners = <String, Map<String, String>>{};
  @override
  Future<Map<String, String>> getAliases(String userId) async =>
      Map.of(owners[userId] ?? {});
  @override
  Future<void> remember(String userId, String alias,
      {required int catalogId, required bool isCardio}) async {
    owners.putIfAbsent(
            userId, () => {})[CalendarCatalogMatcher.normalize(alias)] =
        '${isCardio ? 'cardio' : 'strength'}:$catalogId';
  }
}

CalendarCatalogMatcher _matcher(Map<String, String> aliases) {
  final names = <String, String>{
    'Barbell Squat': 'barbell',
    'Split Squat with Dumbbells': 'dumbbell',
    'Lying Leg Curls': 'machine',
    'Seated Leg Curl': 'machine',
    'Hanging Leg Raise': 'other',
    'Standing Military Press': 'barbell',
    'Incline Dumbbell Press': 'dumbbell',
    'Face Pull': 'cable',
    'Hammer Curls': 'dumbbell',
    'Wide-Grip Lat Pulldown': 'machine',
    'Pullups': 'other',
    'Bent Over Barbell Row': 'barbell',
    'Hyperextensions (Back Extensions)': 'other',
  };
  var id = 0;
  return CalendarCatalogMatcher([
    for (final entry in names.entries)
      CalendarCatalogExercise(
          catalogId: ++id,
          isCardio: false,
          name: entry.key,
          displayName: ExerciseNameKo.get(entry.key),
          equipment: entry.value,
          category: 'strength'),
    const CalendarCatalogExercise(
        catalogId: 1,
        isCardio: true,
        name: 'Walking',
        displayName: '걷기',
        equipment: 'none',
        category: 'cardio'),
    const CalendarCatalogExercise(
        catalogId: 2,
        isCardio: true,
        name: 'Running',
        displayName: '러닝',
        equipment: 'none',
        category: 'cardio'),
  ], preferredAliases: aliases);
}

class _Harness {
  final ProviderContainer container;
  final _ImportNotifier notifier;

  _Harness(this.container, this.notifier);
}

Future<_Harness> _pumpScreen(
  WidgetTester tester,
  RoutineRepository routines,
  _DeviceCalendars device, {
  double textScale = 1,
  bool persist = false,
  DateTime Function()? clock,
}) async {
  final notifier = _ImportNotifier(persist ? routines : null);
  final aliases = _Aliases();
  await notifier.ready;
  final container = ProviderContainer(overrides: [
    if (clock != null) diaryClockProvider.overrideWithValue(clock),
    userIdentityProvider.overrideWith((ref) => ref.watch(_account)),
    routineRepositoryProvider.overrideWithValue(routines),
    deviceCalendarRepositoryProvider.overrideWithValue(device),
    workoutProvider.overrideWith((_) => notifier),
    calendarAliasRepositoryProvider.overrideWithValue(aliases),
    calendarCatalogMatcherProvider.overrideWith((ref) async =>
        _matcher(await aliases.getAliases(ref.watch(_account).userId))),
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: const CalendarImportScreen(),
    ),
  ));
  await tester.pumpAndSettle();
  return _Harness(container, notifier);
}

Future<void> _selectSource(WidgetTester tester, {bool settle = true}) async {
  final dropdown = find.byKey(const Key('externalCalendarSource'));
  await tester.ensureVisible(dropdown);
  await tester.tap(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(find.text('삼성 운동').last);
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

Finder _checkbox(DeviceCalendarEvent event) => find
    .descendant(
      of: find.byKey(ValueKey(event.sourceKey)),
      matching: find.byType(Checkbox),
    )
    .first;

Finder _importButton() => find.byKey(const Key('calendarImportAction'));

Future<void> _review(WidgetTester tester) async {
  if (find.text('운동 검토·저장').evaluate().isEmpty) {
    await _tapVisible(tester, _importButton());
  }
}

Future<void> _saveSelected(WidgetTester tester) async {
  await _review(tester);
  await _tapVisible(tester, _importButton());
}

Future<void> _expand(WidgetTester tester, DeviceCalendarEvent event) async {
  await _tapVisible(tester, find.text(event.title));
}

ParsedCalendarEvent _parse(DeviceCalendarEvent event) =>
    CalendarEventParser(_matcher({})).parse(
        title: event.title,
        description: event.description,
        sourceId: event.sourceKey);

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _resolveDraft(
    WidgetTester tester, CalendarExerciseDraft draft, String choice) async {
  await _review(tester);
  final card = find.byKey(ValueKey('pending-${draft.id}'));
  await _tapVisible(
      tester, find.descendant(of: card, matching: find.byType(TextButton)));
  await _tapVisible(
      tester,
      find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(DropdownButtonFormField<String>)));
  await _tapVisible(tester, find.text(choice).last);
  await _tapVisible(tester, find.text('적용'));
}

DeviceCalendarEvent _event({
  String id = '1',
  String title = '아침 훈련',
  String description = '스쿼트 3세트 10회',
  int dayOffset = 1,
}) {
  final today = DateTime.now();
  final start = DateTime(today.year, today.month, today.day + dayOffset, 10);
  return DeviceCalendarEvent(
    id: id,
    calendarId: '10',
    title: title,
    description: description,
    start: start,
    end: start.add(const Duration(hours: 1)),
    allDay: false,
  );
}

void main() {
  late Database db;
  late RoutineRepository routines;

  setUpAll(() {
    sqfliteFfiInit();
    // Real SQLite, on this isolate: widget fake time need not drive an I/O isolate.
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  setUp(() async {
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    db = await helper.database;
    routines = RoutineRepository(helper);
  });

  tearDown(() => db.close());

  for (final source in ['삼성 운동', '구글 운동']) {
    testWidgets('$source 기본 조회는 오늘부터 30일이고 전날 시작한 일정은 제외한다', (tester) async {
      var now = DateTime(2026, 12, 30, 23, 59);
      final id = source == '삼성 운동' ? '10' : '20';
      DeviceCalendarEvent item(String key, DateTime start) =>
          DeviceCalendarEvent(
            id: key,
            calendarId: id,
            title: key,
            description: '스쿼트 3세트 10회',
            start: start,
            end: start.add(const Duration(days: 2)),
            allDay: start.isUtc,
          );
      final past = item('전날 밤', DateTime(2026, 12, 30, 23));
      final oldAllDay = item('전날 종일', DateTime.utc(2026, 12, 30));
      final today = item('오늘 새벽', DateTime(2026, 12, 31));
      final tomorrow = item('내일 종일', DateTime.utc(2027, 1, 1));
      final outside = item('기간 이후', DateTime(2027, 1, 30));
      final device = _DeviceCalendars()
        ..events = [past, oldAllDay, today, tomorrow, outside];
      await _pumpScreen(tester, routines, device, clock: () => now);
      now = DateTime(2026, 12, 31, 15);
      await _tapVisible(
          tester, find.byKey(const Key('externalCalendarSource')));
      await _tapVisible(tester, find.textContaining(source).last);
      expect(device.requestedRanges.single,
          (DateTime(2026, 12, 31), DateTime(2027, 1, 30)));
      expect(find.text('2026.12.31 ~ 01.29'), findsOneWidget);
      for (final event in [past, oldAllDay, outside]) {
        expect(find.byKey(ValueKey(event.sourceKey)), findsNothing);
      }
      expect(_checkbox(today), findsOneWidget);
      expect(_checkbox(tomorrow), findsOneWidget);
    });
  }

  testWidgets('기본 기간으로 검토 중 자정이 지나면 어제 일정은 저장하지 않는다', (tester) async {
    final event = _event(dayOffset: 0);
    var now = event.start;
    final device = _DeviceCalendars()..events = [event];
    final harness =
        await _pumpScreen(tester, routines, device, clock: () => now);
    await _selectSource(tester);
    await _tapVisible(tester, _checkbox(event));
    await _review(tester);
    now = DateTime(now.year, now.month, now.day + 1);
    await _tapVisible(tester, _importButton());
    expect(harness.notifier.imports, isEmpty);
    expect(find.textContaining('날짜가 바뀌었습니다'), findsOneWidget);
  });

  testWidgets('permission is never prompted until the explicit allow button',
      (tester) async {
    final device = _DeviceCalendars()
      ..permission = false
      ..requestResult = false;
    await _pumpScreen(tester, routines, device);
    expect(device.permissionChecks, 1);
    expect(device.permissionRequests, 0);
    expect(device.calendarQueries, 0);
    expect(device.requestedSources, isEmpty);

    await tester.tap(find.text('캘린더 읽기 허용'));
    await tester.pumpAndSettle();
    expect(device.permissionRequests, 1);
    expect(device.calendarQueries, 0);
    expect(find.textContaining('다시 허용하거나 앱 설정'), findsOneWidget);

    device.requestResult = true;
    await tester.tap(find.text('캘린더 읽기 허용'));
    await tester.pumpAndSettle();
    expect(device.permissionRequests, 2);
    expect(device.calendarQueries, 1);
    expect(device.requestedSources, isEmpty);
    expect(find.byKey(const Key('externalCalendarSource')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'source and event are explicitly selected; missing weight stays zero',
      (tester) async {
    final event = _event();
    final device = _DeviceCalendars()..events = [event];
    final harness = await _pumpScreen(tester, routines, device);
    expect(device.requestedSources, isEmpty);
    expect(find.text(event.title), findsNothing);

    await _selectSource(tester);
    expect(device.requestedSources, ['10']);
    expect(tester.widget<Checkbox>(_checkbox(event)).value, isFalse);
    expect(tester.widget<FilledButton>(_importButton()).onPressed, isNull);
    await _expand(tester, event);
    expect(find.textContaining('직접 설정'), findsWidgets);

    await _tapVisible(tester, _checkbox(event));
    await _saveSelected(tester);
    expect(harness.notifier.imports, hasLength(1));
    final captured = harness.notifier.imports.single;
    expect(captured.plans.keys, [event.dateKey]);
    expect(captured.expected, {event.dateKey: null});
    final exercise = captured.plans[event.dateKey]!.single;
    expect(exercise.id, startsWith('calendar_import_'));
    expect(exercise.name, contains('스쿼트'));
    expect(exercise.sets, 3);
    expect(exercise.setReps, [10, 10, 10]);
    expect(exercise.setWeights, [0, 0, 0]);
    expect(exercise.setStatus, [false, false, false]);
    expect(exercise.setRpe, [null, null, null]);
    expect(exercise.setActualReps, [null, null, null]);
    expect(await db.query('workout_history'), isEmpty);
    expect(device.permissionRequests, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('malformed row stays selectable and can be edited and previewed',
      (tester) async {
    final event = _event(description: '스쿼트 3세트 -10회 60kg');
    final device = _DeviceCalendars()..events = [event];
    final harness = await _pumpScreen(tester, routines, device);
    await _selectSource(tester);
    expect(tester.widget<Checkbox>(_checkbox(event)).onChanged, isNotNull);
    expect(tester.widget<FilledButton>(_importButton()).onPressed, isNull);
    await _expand(tester, event);
    final edit = find.text('가져올 내용 수정');
    await tester.ensureVisible(edit);
    await tester.pumpAndSettle();
    await tester.tap(edit);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '스쿼트 2세트 8회 40kg');
    await tester.tap(find.text('미리보기'));
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(_checkbox(event)).onChanged, isNotNull);
    expect(tester.widget<Checkbox>(_checkbox(event)).value, isFalse);
    expect(find.textContaining('40.0kg'), findsWidgets);

    await _tapVisible(tester, _checkbox(event));
    await _saveSelected(tester);
    final exercise =
        harness.notifier.imports.single.plans[event.dateKey]!.single;
    expect(exercise.setWeights, [40, 40]);
    expect(exercise.setReps, [8, 8]);
    expect(device.events.single.description, '스쿼트 3세트 -10회 60kg');
    expect(tester.takeException(), isNull);
  });

  testWidgets('natural schedule remains selectable despite ranges and notes',
      (tester) async {
    final event = _event(
      title: '🏋️ W5 스쿼트 77.5×5 / 90×5 / 102.5×5+',
      description: 'C2 1주차 · 스쿼트 TM 120kg\n'
          '[보조 운동]\n불가리안 스플릿 스쿼트 한 손 12~16kg 3×8~10\n'
          '레그 컬 3×10~12\n행잉 레그 레이즈 3×10~15\n걷기 10분\n'
          '마지막 세트 + = 최대 반복 / 목표+5회 이상이면 다음 사이클 한 칸 더',
    );
    final device = _DeviceCalendars()..events = [event];
    await _pumpScreen(tester, routines, device);
    await _selectSource(tester);
    expect(tester.widget<Checkbox>(_checkbox(event)).onChanged, isNotNull);
    await _tapVisible(tester, _checkbox(event));
    expect(tester.widget<Checkbox>(_checkbox(event)).value, isTrue);
    expect(find.text('가져올 내용 수정'), findsNothing);
    await _review(tester);
    expect(find.text('저장할 날짜'), findsOneWidget);
    await _tapVisible(tester, find.byTooltip('일정 선택으로 돌아가기'));
    expect(tester.widget<Checkbox>(_checkbox(event)).value, isTrue);
    expect(find.text('가져올 내용 수정'), findsNothing);
  });

  testWidgets('recorded dates can be reviewed and cannot be overwritten',
      (tester) async {
    final completed = _event(id: '1', title: '완료한 날짜');
    final successful = _event(id: '2', title: '세트 성공 날짜', dayOffset: 2);
    final rpeOnly = _event(id: '3', title: 'RPE 기록 날짜', dayOffset: 3);
    final actualOnly = _event(id: '4', title: '실제 반복 기록 날짜', dayOffset: 4);
    await db.insert('workout_session_commits', {
      'user_id': 'calendar-a',
      'session_id': 'completed',
      'date': completed.dateKey,
    });
    final plan = Exercise.initial(
        id: 'existing', name: '스쿼트', sets: 1, reps: 10, weight: 30);
    await routines.saveDayPlan('calendar-a', successful.dateKey, [
      plan.copyWith(setStatus: [true])
    ]);
    await routines.saveDayPlan('calendar-a', rpeOnly.dateKey, [
      plan.copyWith(setRpe: [8])
    ]);
    await routines.saveDayPlan('calendar-a', actualOnly.dateKey, [
      plan.copyWith(setActualReps: [7])
    ]);
    final device = _DeviceCalendars()
      ..events = [completed, successful, rpeOnly, actualOnly];
    final harness = await _pumpScreen(tester, routines, device);
    await _selectSource(tester);
    for (final event in device.events) {
      // Later cards have not been built yet by the lazy ListView.
      await tester.scrollUntilVisible(
        find.text(event.title),
        160,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 20,
      );
      await tester.pumpAndSettle();
      expect(tester.widget<Checkbox>(_checkbox(event)).onChanged, isNotNull,
          reason: event.title);
      expect(tester.widget<Checkbox>(_checkbox(event)).value, isFalse);
    }
    expect(tester.widget<FilledButton>(_importButton()).onPressed, isNull);
    expect(harness.notifier.imports, isEmpty);
    expect(
        await routines.getDayPlanJson('calendar-a', completed.dateKey), isNull);
    expect(
        (await routines.loadDayPlan('calendar-a', rpeOnly.dateKey))!
            .single
            .setRpe,
        [8]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('natural plan is reviewed and saved to SQLite without duplicates',
      (tester) async {
    final event = _event(
      title: '🏋️ W5 스쿼트 77.5×5 / 90×5 / 102.5×5+',
      description: 'C2 1주차 · 스쿼트 TM 120kg\n[보조 운동]\n'
          '불가리안 스플릿 스쿼트 한 손 12~16kg 3×8~10\n'
          '레그 컬 3×10~12\n행잉 레그 레이즈 3×10~15\n걷기 10분\n'
          '마지막 세트 + = 최대 반복 / 목표+5회 이상이면 다음 사이클 한 칸 더',
    );
    final device = _DeviceCalendars()..events = [event];
    final harness = await _pumpScreen(tester, routines, device, persist: true);
    await _selectSource(tester);
    await _tapVisible(tester, _checkbox(event));
    await _review(tester);
    expect(harness.notifier.imports, isEmpty);
    final curl =
        _parse(event).planDrafts.singleWhere((d) => d.rawName == '레그 컬');
    await _resolveDraft(tester, curl, '라잉 레그 컬');
    await _saveSelected(tester);
    expect(harness.container.read(nutritionRevisionProvider), 0);
    final saved = (await routines.loadDayPlan('calendar-a', event.dateKey))!;
    expect(saved, hasLength(5));
    expect(saved.first.setWeights, [77.5, 90, 102.5]);
    expect(saved.first.calendarDetails!.amrap, [false, false, true]);
    final split = saved.singleWhere((e) => e.name.contains('스플릿'));
    expect(split.calendarDetails!.perHand, isTrue);
    expect(split.calendarDetails!.minWeights, [12, 12, 12]);
    expect(split.calendarDetails!.maxWeights, [16, 16, 16]);
    expect(split.calendarDetails!.repMax, [10, 10, 10]);
    expect(saved.every((e) => e.setStatus.every((v) => !v)), isTrue);
    expect(await db.query('workout_history'), isEmpty);
    expect(await db.query('cardio_history'), isEmpty);
    final before = await routines.getDayPlanJson('calendar-a', event.dateKey);
    await _tapVisible(tester, _checkbox(event));
    await _saveSelected(tester);
    expect(harness.notifier.imports, hasLength(2),
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((w) => w.data)
            .join('\n'));
    expect(await routines.getDayPlanJson('calendar-a', event.dateKey), before);
    expect(await db.query('workout_day_plans'), hasLength(1));
    expect(find.text('이미 같은 내용으로 가져온 일정입니다.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('completed source keeps actual and planned sets plus manual rows',
      (tester) async {
    final event = _event(
        dayOffset: -1,
        title: '✅ ⚠️ 디로드 W4 OHP 22.5×5 / 30×5 / 35×5',
        description: '완 / 16세트 전부 성공 / 피로도 10/100\n'
            'OHP 22.5×5 / 30×5 / 40×5 (3세트는 계획 35보다 무겁게)\n'
            '인클라인 덤벨 프레스 22.5kg 3×10\n페이스 풀 32.5kg 3×10\n'
            '해머 컬 12.5kg 3×12\n행잉 레그 레이즈 4×12 (맨몸)\n유산소 15분\n'
            '---\nC1 4주차 · OHP TM 57.5kg\n[보조 운동]\n'
            '인클라인 덤벨 프레스 한 손 22~26kg 3×8~12\n'
            '페이스 풀 3×15\n해머 컬 한 손 12~16kg 3×10~12\n'
            '행잉 레그 레이즈 3×12\n참고: 휴식 1분30초');
    final manual = Exercise.initial(
        id: 'manual', name: '나의 스트레칭', sets: 1, reps: 10, weight: 0);
    await routines.saveDayPlan('calendar-a', event.dateKey, [manual]);
    final device = _DeviceCalendars()..events = [event];
    final harness = await _pumpScreen(tester, routines, device, persist: true);
    await _tapVisible(tester, find.textContaining(' ~ '));
    final yesterday = DateUtils.dateOnly(event.start);
    Navigator.of(tester.element(find.byType(DateRangePickerDialog)))
        .pop(DateTimeRange(start: yesterday, end: yesterday));
    await tester.pumpAndSettle();
    await _selectSource(tester);
    expect(device.requestedRanges.single.$1, yesterday);
    await _tapVisible(tester, _checkbox(event));
    final cardio =
        _parse(event).performedDrafts.singleWhere((d) => d.rawName == '유산소');
    await _resolveDraft(tester, cardio, '원래 이름으로 사용');
    await _saveSelected(tester);
    final saved = (await routines.loadDayPlan('calendar-a', event.dateKey))!;
    expect(saved, hasLength(7));
    expect(saved.first.toJson(), manual.toJson());
    final ohp = saved.singleWhere((e) => e.calendarDetails?.rawName == 'OHP');
    expect(ohp.setWeights, [22.5, 30, 40]);
    expect(ohp.calendarDetails!.plannedWeights, [22.5, 30, 35]);
    expect(ohp.calendarDetails!.isScheduledDeload, isTrue);
    final hanging = saved.singleWhere((e) => e.name.contains('행잉'));
    expect(hanging.sets, 4);
    expect(hanging.calendarDetails!.plannedWeights, hasLength(3));
    expect(hanging.setActualReps, [12, 12, 12, 12]);
    expect(await db.query('workout_history'), hasLength(16));
    final cardioRows = await db.query('cardio_history');
    expect(cardioRows, hasLength(1));
    expect(cardioRows.single['duration_minutes'], 15);
    expect(await db.query('progression_history'), isEmpty);
    expect(await db.query('workout_session_commits'), hasLength(1));
    expect(harness.container.read(nutritionRevisionProvider), 1);
    await _tapVisible(tester, _checkbox(event));
    // This source still needs its custom cardio confirmation on replay.
    await _resolveDraft(tester, cardio, '원래 이름으로 사용');
    await _saveSelected(tester);
    expect(await db.query('workout_history'), hasLength(16));
    expect(await db.query('cardio_history'), hasLength(1));
    expect(find.text('이미 같은 내용으로 가져온 일정입니다.'), findsOneWidget);
    expect(harness.container.read(nutritionRevisionProvider), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bad row blocks atomically until excluded and preserves old plan',
      (tester) async {
    final event = _event(description: '스쿼트 2세트 8회 40kg\n해머 컬\n걷기 10분');
    final manual = Exercise.initial(
        id: 'manual', name: '스트레칭', sets: 1, reps: 10, weight: 0);
    await routines.saveDayPlan('calendar-a', event.dateKey, [manual]);
    final device = _DeviceCalendars()..events = [event];
    final harness = await _pumpScreen(tester, routines, device, persist: true);
    await _selectSource(tester);
    await _tapVisible(tester, _checkbox(event));
    await _review(tester);
    expect(harness.notifier.imports, isEmpty);
    expect(
        (await routines.loadDayPlan('calendar-a', event.dateKey))!
            .single
            .toJson(),
        manual.toJson());
    final bad =
        _parse(event).planDrafts.singleWhere((d) => d.rawName == '해머 컬');
    await _expand(tester, event);
    await _tapVisible(
        tester,
        find.descendant(
            of: find.byKey(ValueKey('draft-${bad.id}')),
            matching: find.byType(FilterChip)));
    await tester.tap(_importButton());
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('가져온 운동 계획을 반영할까요?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '가져오기'));
    await tester.pumpAndSettle();
    final saved = (await routines.loadDayPlan('calendar-a', event.dateKey))!;
    expect(saved, hasLength(3));
    expect(saved.first.toJson(), manual.toJson());
    expect(saved.any((e) => e.name.contains('해머')), isFalse);
    expect(saved.last.isCardio, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'account switch ignores late calendar response and clears selection',
      (tester) async {
    final pending = Completer<List<DeviceCalendarEvent>>();
    final oldEvent = _event(title: '이전 계정의 늦은 일정');
    final device = _DeviceCalendars()..respond = () => pending.future;
    addTearDown(() {
      if (!pending.isCompleted) pending.complete([]);
    });
    final harness = await _pumpScreen(tester, routines, device);
    await _selectSource(tester, settle: false);
    expect(device.requestedSources, ['10']);
    harness.container.read(_account.notifier).state =
        const TokenUserIdentity('calendar-b');
    await tester.pumpAndSettle();
    pending.complete([oldEvent]);
    await tester.pumpAndSettle();
    expect(find.text(oldEvent.title), findsNothing);
    expect(find.byType(Checkbox), findsNothing);
    expect(device.requestedSources, ['10']);
    expect(harness.notifier.imports, isEmpty);
    expect(tester.widget<FilledButton>(_importButton()).onPressed, isNull);
    expect(await db.query('workout_day_plans'), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings launch failure is displayed without an uncaught future',
      (tester) async {
    final device = _DeviceCalendars()
      ..permission = false
      ..settingsError = const DeviceCalendarException(
        DeviceCalendarErrorCode.unsupported,
        'Settings unavailable',
      );
    await _pumpScreen(tester, routines, device);
    await tester.tap(find.text('앱 권한 설정'));
    await tester.pumpAndSettle();
    expect(device.settingsOpens, 1);
    expect(find.textContaining('Android 휴대폰'), findsOneWidget);
    expect(device.permissionRequests, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('permission screen fits 320px with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final device = _DeviceCalendars()..permission = false;
    await _pumpScreen(tester, routines, device, textScale: 1.6);
    await tester.ensureVisible(find.text('캘린더 읽기 허용'));
    expect(find.text('캘린더 읽기 허용'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(device.permissionRequests, 0);
  });

  for (final scale in [1.3, 1.6]) {
    testWidgets('기본 19pt와 배율 $scale 종목 카드와 상세가 320px에 맞는다', (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final event = _event(description: '스쿼트 2세트 8회 40kg');
      final device = _DeviceCalendars()..events = [event];
      final harness =
          await _pumpScreen(tester, routines, device, textScale: scale);
      await _selectSource(tester);
      await _expand(tester, event);
      final draft = _parse(event).planDrafts.single;
      final card = find.byKey(ValueKey('draft-${draft.id}'));
      await tester.scrollUntilVisible(card, 200,
          scrollable: find.byType(Scrollable).first);
      expect(tester.widget(card), isA<AppCard>());
      expect(find.descendant(of: card, matching: find.byType(AppCard)),
          findsNothing);
      expect(find.text('1–2세트'), findsOneWidget);
      expect(find.text('스쿼트 2세트 8회 40kg'), findsNothing);
      final details = find.byKey(ValueKey('draft-details-${draft.id}'));
      await _tapVisible(
          tester, find.descendant(of: details, matching: find.text('상세')));
      expect(find.text('스쿼트 2세트 8회 40kg'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _tapVisible(
          tester, find.descendant(of: details, matching: find.text('상세')));
      await _tapVisible(tester, _checkbox(event));
      await _saveSelected(tester);
      expect(
          harness
              .notifier.imports.single.plans[event.dateKey]!.single.setWeights,
          [40, 40]);
      expect(device.events.single.description, '스쿼트 2세트 8회 40kg');
      expect(tester.takeException(), isNull);
    });
  }
}
