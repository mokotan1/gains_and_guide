// Focused review probes, intentionally outside test/ while fixes are coordinated.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/core/workout_provider.dart';
import 'package:gains_and_guide/features/calendar_import/application/calendar_import_providers.dart';
import 'package:gains_and_guide/features/calendar_import/data/device_calendar_repository.dart';
import 'package:gains_and_guide/features/calendar_import/domain/calendar_catalog_matcher.dart';
import 'package:gains_and_guide/features/calendar_import/domain/calendar_event_parser.dart';
import 'package:gains_and_guide/features/calendar_import/domain/device_calendar.dart';
import 'package:gains_and_guide/features/calendar_import/presentation/calendar_draft_editor.dart';
import 'package:gains_and_guide/features/calendar_import/presentation/calendar_import_screen.dart';
import 'package:gains_and_guide/features/routine/data/routine_repository.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../mocks/fake_deload_service.dart';
import '../../../mocks/fake_workout_service.dart';

final _account = StateProvider((ref) => const TokenUserIdentity('A'));
CalendarCatalogMatcher _matcher() => CalendarCatalogMatcher(const [
      CalendarCatalogExercise(
          catalogId: 1,
          isCardio: false,
          name: 'Barbell Squat',
          displayName: '스쿼트',
          equipment: 'barbell'),
    ]);

class _Device extends DeviceCalendarRepository {
  final List<DeviceCalendarEvent> events;
  _Device(this.events);
  @override
  Future<bool> hasPermission() async => true;
  @override
  Future<List<DeviceCalendarSource>> listCalendars() async => const [
        DeviceCalendarSource(id: '1', name: '운동 캘린더', isVisible: true),
      ];
  @override
  Future<List<DeviceCalendarEvent>> listEvents(
          {required String calendarId,
          required DateTime start,
          required DateTime endExclusive}) async =>
      events;
}

class _Notifier extends WorkoutNotifier {
  final imports = <Map<String, List<Exercise>>>[];
  final entered = Completer<void>();
  Completer<void>? release;
  _Notifier()
      : super(FakeWorkoutService(), FakeDeloadService(),
            const TokenUserIdentity('A'));
  @override
  Future<int> importCalendarWorkouts(Map<String, List<Exercise>> planned,
      Map<String, List<Exercise>> completed,
      {required Map<String, String?> expectedPlans}) async {
    imports.add({...planned, ...completed});
    if (!entered.isCompleted) entered.complete();
    await release?.future;
    return {...planned.keys, ...completed.keys}.length;
  }
}

DeviceCalendarEvent _event(String description) {
  final start = DateTime.now().subtract(const Duration(days: 1));
  return DeviceCalendarEvent(
      id: 'one',
      calendarId: '1',
      title: '훈련',
      description: description,
      start: start,
      end: start.add(const Duration(hours: 1)),
      allDay: false);
}

Future<ProviderContainer> _screen(WidgetTester tester, RoutineRepository repo,
    _Notifier notifier, DeviceCalendarEvent event) async {
  await notifier.ready;
  final container = ProviderContainer(overrides: [
    userIdentityProvider.overrideWith((ref) => ref.watch(_account)),
    routineRepositoryProvider.overrideWithValue(repo),
    deviceCalendarRepositoryProvider.overrideWithValue(_Device([event])),
    calendarCatalogMatcherProvider.overrideWith((ref) async => _matcher()),
    workoutProvider.overrideWith((ref) => notifier),
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
          theme: AppTheme.lightTheme, home: const CalendarImportScreen())));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('externalCalendarSource')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('운동 캘린더').last);
  await tester.pumpAndSettle();
  final checkbox = find.descendant(
      of: find.byKey(ValueKey(event.sourceKey)),
      matching: find.byType(Checkbox));
  await tester.ensureVisible(checkbox);
  await tester.tap(checkbox);
  await tester.pumpAndSettle();
  await tester.tap(_import());
  await tester.pumpAndSettle();
  return container;
}

Finder _import() => find.byKey(const Key('calendarImportAction'));

void main() {
  late Database db;
  late RoutineRepository repository;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });
  setUp(() async {
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    db = await helper.database;
    repository = RoutineRepository(helper);
  });
  tearDown(() => db.close());

  testWidgets(
      'reopening a confirmed editor preserves prior numeric corrections',
      (tester) async {
    final matcher = _matcher();
    final draft = CalendarEventParser(matcher)
        .parse(title: '계획', description: '스쿼트 1세트 5회 35kg', sourceId: 'event')
        .planDrafts
        .single;
    final corrected = draft.exercise!
        .copyWith(weight: 40, setWeights: [40], reps: 8, setReps: [8]);
    Exercise? result;
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Builder(
            builder: (context) => Scaffold(
                body: FilledButton(
                    onPressed: () async {
                      result = await showDialog<Exercise>(
                          context: context,
                          builder: (_) => CalendarDraftEditor(
                              draft: draft,
                              matcher: matcher,
                              current: corrected));
                    },
                    child: const Text('open'))))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('적용'));
    await tester.pumpAndSettle();
    expect(result!.setWeights, [40],
        reason: 'confirmed weight must not revert to source');
    expect(result!.setReps, [8]);
  });

  testWidgets('actual range is not converted into invented performed counts',
      (tester) async {
    final event = _event('[계획]\n스쿼트 1세트 5회 35kg\n[실적]\n스쿼트 1세트 5~8회 40kg');
    final notifier = _Notifier();
    await _screen(tester, repository, notifier, event);
    expect(find.text('확인할 운동 1개 보기'), findsOneWidget);
    await tester.tap(_import());
    await tester.pumpAndSettle();
    expect(find.byType(CalendarDraftEditor), findsOneWidget);
    expect(notifier.imports, isEmpty,
        reason: 'a range needs exact confirmation; captured actuals: '
            '${notifier.imports.expand((m) => m.values).expand((e) => e).map((e) => e.setActualReps).toList()}');
  });

  testWidgets('range confirmation requires exact actuals and fits large text',
      (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final matcher = _matcher();
    final draft = CalendarEventParser(matcher)
        .parse(
            title: '완료',
            description: '[실적]\n스쿼트 1세트 5~8회 40kg',
            sourceId: 'range')
        .performedDrafts
        .single;
    Exercise? result;
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!),
        home: Builder(
            builder: (context) => Scaffold(
                body: FilledButton(
                    onPressed: () async {
                      result = await showDialog<Exercise>(
                          context: context,
                          builder: (_) => CalendarDraftEditor(
                              draft: draft,
                              matcher: matcher,
                              requireActuals: true));
                    },
                    child: const Text('open'))))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('적용'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(result, isNull);
    final actual = find.byKey(const ValueKey('draft-actual-0'));
    await tester.ensureVisible(actual);
    await tester.pumpAndSettle();
    await tester.enterText(actual, '8');
    await tester.tap(find.text('적용'));
    await tester.pumpAndSettle();
    expect(result!.setActualReps, [8]);
    expect(result!.setReps, [5]);
    expect(result!.calendarDetails!.repMax, [8]);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'switching account while import waits unlocks the new account screen',
      (tester) async {
    final event = _event('스쿼트 1세트 5회 35kg');
    final notifier = _Notifier()..release = Completer<void>();
    final container = await _screen(tester, repository, notifier, event);
    await tester.tap(_import());
    await tester.pump();
    await notifier.entered.future;
    container.read(_account.notifier).state = const TokenUserIdentity('B');
    await tester.pump();
    notifier.release!.complete();
    await tester.pump(const Duration(seconds: 1));
    final refresh = find.widgetWithText(TextButton, '캘린더 목록 새로고침');
    expect(tester.widget<TextButton>(refresh).onPressed, isNotNull,
        reason: 'the previous owner must not leave _saving locked');
  });
}
