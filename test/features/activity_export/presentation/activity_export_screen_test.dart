import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/user_identity.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/features/activity_export/application/activity_export_service.dart';
import 'package:gains_and_guide/features/activity_export/application/activity_share_service.dart';
import 'package:gains_and_guide/features/activity_export/domain/activity_export.dart';
import 'package:gains_and_guide/features/activity_export/presentation/activity_export_screen.dart';
import 'package:gains_and_guide/features/workout_review/domain/session_review_generator.dart';

class _Identity implements UserIdentity {
  const _Identity(this.userId);
  @override
  final String userId;
}

final _accountProvider =
    StateProvider<UserIdentity>((_) => const _Identity('account-a'));

class _ExportService extends ActivityExportService {
  _ExportService(this.generateDocument)
      : super(DatabaseHelper.instance,
            userIdentity: const _Identity('account-a'));

  Future<ActivityExportDocument> Function(ActivityExportOptions)
      generateDocument;
  final options = <ActivityExportOptions>[];

  @override
  Future<ActivityExportDocument> generate(ActivityExportOptions options) {
    this.options.add(options);
    return generateDocument(options);
  }
}

class _ShareService extends ActivityShareService {
  _ShareService() : super(invoke: (_) => throw StateError('native is fake'));

  final summaries = <ActivityExportDocument>[];
  final files = <ActivityExportDocument>[];
  final origins = <Rect?>[];
  Future<ActivityShareOutcome> Function() respond =
      () async => ActivityShareOutcome.opened;

  @override
  Future<ActivityShareOutcome> shareSummary(ActivityExportDocument document,
      {Rect? origin}) {
    summaries.add(document);
    origins.add(origin);
    return respond();
  }

  @override
  Future<ActivityShareOutcome> shareFiles(ActivityExportDocument document,
      {Rect? origin}) {
    files.add(document);
    origins.add(origin);
    return respond();
  }
}

ActivityExportDocument _document({
  String title = '2026년 운동 기록',
  String summary = '스쿼트 3세트와 걷기 20분을 기록했습니다.',
  String details = '2026-12-04 스쿼트 60kg 5회\n걷기 20분',
  bool empty = false,
}) =>
    ActivityExportDocument(
      title: title,
      summary: summary,
      details: details,
      strengthSetCount: empty ? 0 : 3,
      cardioRecordCount: empty ? 0 : 1,
      foodRecordCount: 0,
      planDayCount: 2,
      files: [
        ActivityExportFile(
            name: 'details.txt', mimeType: 'text/plain', content: details),
        const ActivityExportFile(
            name: 'workouts.csv',
            mimeType: 'text/csv',
            content: '운동,중량\n스쿼트,60'),
      ],
    );

Future<ProviderContainer> _pumpScreen(
  WidgetTester tester, {
  required _ExportService export,
  required _ShareService share,
  ActivityExportScreen screen = const ActivityExportScreen(),
  double textScale = 1,
}) async {
  final container = ProviderContainer(overrides: [
    userIdentityProvider.overrideWith((ref) => ref.watch(_accountProvider)),
    activityExportServiceProvider.overrideWithValue(export),
    activityShareServiceProvider.overrideWithValue(share),
    apiClientProvider
        .overrideWith((_) => throw StateError('공유 화면은 HTTP를 쓰지 않음')),
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: screen,
    ),
  ));
  await tester.pump();
  return container;
}

Future<void> _reveal(WidgetTester tester, Finder finder) async {
  tester
      .state<ScrollableState>(find.byType(Scrollable).first)
      .position
      .jumpTo(0);
  await tester.pump();
  await tester.scrollUntilVisible(finder, 200,
      scrollable: find.byType(Scrollable).first, maxScrolls: 60);
  await tester.ensureVisible(finder);
  await tester.pump();
}

Finder get _summaryButton =>
    find.byKey(const Key('activityExportShareSummary'));
Finder get _filesButton => find.byKey(const Key('activityExportShareFiles'));

void main() {
  testWidgets('오늘 포함 7일과 세트 중량·식단 포함이 기본이며 실제 기록 글을 공유한다', (tester) async {
    final document = _document();
    final export = _ExportService((_) async => document);
    final share = _ShareService();
    await _pumpScreen(tester, export: export, share: share);
    await tester.pumpAndSettle();

    final options = export.options.single;
    final today = DateUtils.dateOnly(DateTime.now());
    expect(options.end, today);
    expect(options.start, DateTime(today.year, today.month, today.day - 6));
    expect(options.includeNutrition, isTrue);
    expect(options.includeRecordedWeights, isTrue);
    expect(options.includeBodyProfile, isFalse);
    await _reveal(tester, _summaryButton);
    expect(find.text(document.title), findsOneWidget);
    expect(find.text('근력 3세트'), findsOneWidget);
    expect(find.text(document.summary), findsOneWidget);
    await tester.tap(_summaryButton);
    await tester.pumpAndSettle();

    expect(share.summaries, [same(document)]);
    expect(share.origins.single, isNotNull);
    expect(share.origins.single!.width, greaterThan(0));
    expect(share.origins.single!.height, greaterThan(0));
    expect(find.text('공유할 앱 선택창을 열었어요.'), findsOneWidget);
    expect(find.textContaining('공유 완료'), findsNothing);
  });

  testWidgets('공유 취소는 성공 안내 없이 같은 미리보기를 유지한다', (tester) async {
    final document = _document();
    final export = _ExportService((_) async => document);
    final share = _ShareService()
      ..respond = () async => ActivityShareOutcome.dismissed;
    await _pumpScreen(tester, export: export, share: share);
    await tester.pumpAndSettle();
    await _reveal(tester, _summaryButton);
    await tester.tap(_summaryButton);
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsNothing);
    expect(find.text(document.title), findsOneWidget);
    expect(tester.widget<FilledButton>(_summaryButton).onPressed, isNotNull);
    expect(export.options, hasLength(1));
  });

  testWidgets('네이티브 오류와 미지원 결과에서도 문서를 보존하고 재시도한다', (tester) async {
    final document = _document();
    final export = _ExportService((_) async => document);
    final share = _ShareService()
      ..respond = () async => throw StateError('native failed');
    await _pumpScreen(tester, export: export, share: share);
    await tester.pumpAndSettle();
    await _reveal(tester, _summaryButton);
    await tester.tap(_summaryButton);
    await tester.pumpAndSettle();
    expect(find.textContaining('공유를 시작하지 못했어요'), findsOneWidget);
    expect(find.text(document.title), findsOneWidget);
    share.respond = () async => ActivityShareOutcome.unavailable;
    await _reveal(tester, _filesButton);
    await tester.tap(_filesButton);
    await tester.pumpAndSettle();
    expect(find.textContaining('이 기기에서 공유를 시작할 수 없어요'), findsOneWidget);
    expect(share.files, [same(document)]);
    expect(export.options, hasLength(1));
    expect(tester.widget<OutlinedButton>(_filesButton).onPressed, isNotNull);
  });

  testWidgets('중복 클릭을 막고 공유 중 기간과 포함 항목을 잠근다', (tester) async {
    final export = _ExportService((_) async => _document());
    final pending = Completer<ActivityShareOutcome>();
    final share = _ShareService()..respond = () => pending.future;
    await _pumpScreen(tester, export: export, share: share);
    await tester.pumpAndSettle();
    await _reveal(tester, _summaryButton);
    final callback = tester.widget<FilledButton>(_summaryButton).onPressed!;
    callback();
    callback();
    await tester.pump();

    expect(share.summaries, hasLength(1));
    expect(tester.widget<FilledButton>(_summaryButton).onPressed, isNull);
    await _reveal(tester, find.text('최근 30일'));
    expect(
        tester
            .widget<OutlinedButton>(
                find.widgetWithText(OutlinedButton, '최근 30일'))
            .onPressed,
        isNull);
    expect(
        tester
            .widget<SwitchListTile>(
                find.byKey(const Key('activityExportNutrition')))
            .onChanged,
        isNull);
    pending.complete(ActivityShareOutcome.dismissed);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<SwitchListTile>(
                find.byKey(const Key('activityExportNutrition')))
            .onChanged,
        isNotNull);
  });

  testWidgets('포함 항목 변경 시 이전 문서를 즉시 지우고 늦은 결과를 버린다', (tester) async {
    final first = Completer<ActivityExportDocument>();
    final second = Completer<ActivityExportDocument>();
    final export = _ExportService(
        (options) => options.includeNutrition ? first.future : second.future);
    await _pumpScreen(tester, export: export, share: _ShareService());
    await _reveal(tester, find.byKey(const Key('activityExportNutrition')));
    await tester.tap(find.byKey(const Key('activityExportNutrition')));
    await tester.pump();
    expect(export.options, hasLength(2));
    expect(export.options.last.includeNutrition, isFalse);
    second.complete(_document(title: '식단을 제외한 새 기록'));
    await tester.pumpAndSettle();
    first.complete(_document(title: '늦게 도착한 이전 기록'));
    await tester.pumpAndSettle();

    await _reveal(tester, find.text('식단을 제외한 새 기록'));
    expect(find.text('늦게 도착한 이전 기록'), findsNothing);
    expect(find.text('포함 정보: 운동·활동 · 세트 중량'), findsOneWidget);
    await _reveal(tester, find.byKey(const Key('activityExportBodyProfile')));
    await tester.tap(find.byKey(const Key('activityExportBodyProfile')));
    await tester.pumpAndSettle();
    expect(export.options.last.includeBodyProfile, isTrue);
  });

  testWidgets('기간 변경 전 요청이 늦게 끝나도 최신 기간 문서만 공유한다', (tester) async {
    final first = Completer<ActivityExportDocument>();
    final second = Completer<ActivityExportDocument>();
    var calls = 0;
    final export =
        _ExportService((_) => ++calls == 1 ? first.future : second.future);
    final share = _ShareService();
    await _pumpScreen(tester, export: export, share: share);
    await tester.tap(find.text('최근 30일'));
    await tester.pump();
    expect(export.options, hasLength(2));
    final latest = export.options.last;
    expect(latest.end.difference(latest.start).inDays, 29);
    second.complete(_document(title: '30일 기록'));
    await tester.pumpAndSettle();
    first.complete(_document(title: '7일 기록'));
    await tester.pumpAndSettle();
    await _reveal(tester, _summaryButton);
    await tester.tap(_summaryButton);
    await tester.pumpAndSettle();
    expect(share.summaries.single.title, '30일 기록');
    expect(find.text('7일 기록'), findsNothing);
  });

  testWidgets('다른 계정 소유 평가를 전달받아 처음 진입하면 평가를 내보내지 않는다', (tester) async {
    final review =
        SessionReviewGenerator.generate(date: '2026-12-04', exercises: []);
    final export = _ExportService((_) async => _document());
    await _pumpScreen(tester,
        export: export,
        share: _ShareService(),
        screen: ActivityExportScreen(
            review: review, reviewOwnerId: 'previous-account'));
    await tester.pumpAndSettle();
    expect(export.options.single.review, isNull);
  });

  testWidgets('현재 계정 소유 평가로 진입하면 평가를 포함한다', (tester) async {
    final review =
        SessionReviewGenerator.generate(date: '2026-12-04', exercises: []);
    final export = _ExportService((_) async => _document());
    await _pumpScreen(tester,
        export: export,
        share: _ShareService(),
        screen:
            ActivityExportScreen(review: review, reviewOwnerId: 'account-a'));
    await tester.pumpAndSettle();
    expect(export.options.single.review, same(review));
  });

  testWidgets('열린 화면의 평가 소유자가 바뀌면 평가를 버리고 다시 복구하지 않는다', (tester) async {
    final review =
        SessionReviewGenerator.generate(date: '2026-12-04', exercises: []);
    final export = _ExportService((_) async => _document());
    final container = await _pumpScreen(tester,
        export: export,
        share: _ShareService(),
        screen:
            ActivityExportScreen(review: review, reviewOwnerId: 'account-a'));
    await tester.pumpAndSettle();
    expect(export.options.single.review, same(review));
    for (final owner in ['account-b', 'account-a']) {
      await tester.pumpWidget(UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
              theme: AppTheme.lightTheme,
              builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(1)),
                  child: child!),
              home:
                  ActivityExportScreen(review: review, reviewOwnerId: owner))));
      await tester.pumpAndSettle();
      expect(export.options.last.review, isNull);
    }
    expect(export.options, hasLength(3));
  });

  testWidgets('계정 변경은 기존 미리보기와 전달받은 평가를 버리고 이전 완료를 무시한다', (tester) async {
    final oldAccount = Completer<ActivityExportDocument>();
    final newAccount = Completer<ActivityExportDocument>();
    final review =
        SessionReviewGenerator.generate(date: '2026-12-04', exercises: []);
    var calls = 0;
    final export = _ExportService(
        (_) => ++calls == 1 ? oldAccount.future : newAccount.future);
    final share = _ShareService();
    final container = await _pumpScreen(tester,
        export: export,
        share: share,
        screen: ActivityExportScreen(review: review));
    expect(export.options.first.review, same(review));
    container.read(_accountProvider.notifier).state =
        const _Identity('account-b');
    await tester.pump();
    expect(export.options.last.review, isNull);
    newAccount.complete(_document(title: '새 계정 기록'));
    await tester.pumpAndSettle();
    oldAccount.complete(_document(title: '이전 계정 비공개 기록'));
    await tester.pumpAndSettle();
    await _reveal(tester, _summaryButton);
    expect(find.text('이전 계정 비공개 기록'), findsNothing);
    await tester.tap(_summaryButton);
    await tester.pumpAndSettle();
    expect(share.summaries.single.title, '새 계정 기록');
  });

  testWidgets('계정 전환은 민감정보 선택과 미리보기를 초기화하고 늦은 민감정보 결과를 버린다', (tester) async {
    final lateOldAccount = Completer<ActivityExportDocument>();
    final newAccount = Completer<ActivityExportDocument>();
    final sensitive = _document(
        title: 'A 계정 민감정보 기록',
        summary: 'A 계정의 식단과 신체정보',
        details: 'A 계정의 음식, 체중과 근육량');
    final clean = _document(
        title: 'B 계정 운동 기록', summary: 'B 계정 운동 요약', details: 'B 계정 운동 상세');
    var calls = 0;
    final export = _ExportService((_) {
      switch (++calls) {
        case 2:
          return lateOldAccount.future;
        case 3:
          return Future.value(sensitive);
        case 4:
          return newAccount.future;
        default:
          return Future.value(_document());
      }
    });
    final share = _ShareService();
    final container = await _pumpScreen(tester, export: export, share: share);
    await tester.pumpAndSettle();
    await _reveal(
        tester, find.byKey(const Key('activityExportRecordedWeights')));
    await tester.tap(find.byKey(const Key('activityExportRecordedWeights')));
    await tester.pump();
    await _reveal(tester, find.byKey(const Key('activityExportBodyProfile')));
    await tester.tap(find.byKey(const Key('activityExportBodyProfile')));
    await tester.pumpAndSettle();
    expect(export.options.last.includeNutrition, isTrue);
    expect(export.options.last.includeBodyProfile, isTrue);
    await _reveal(tester, find.text(sensitive.title));

    container.read(_accountProvider.notifier).state =
        const _Identity('account-b');
    await tester.pump();
    expect(find.text(sensitive.title), findsNothing);
    expect(export.options.last.includeNutrition, isFalse);
    expect(export.options.last.includeBodyProfile, isFalse);
    expect(export.options.last.includeRecordedWeights, isFalse);
    await _reveal(tester, find.byKey(const Key('activityExportNutrition')));
    expect(
        tester
            .widget<SwitchListTile>(
                find.byKey(const Key('activityExportNutrition')))
            .value,
        isFalse);
    await _reveal(tester, find.byKey(const Key('activityExportBodyProfile')));
    expect(
        tester
            .widget<SwitchListTile>(
                find.byKey(const Key('activityExportBodyProfile')))
            .value,
        isFalse);
    lateOldAccount.complete(sensitive);
    await tester.pump();
    expect(find.text(sensitive.title), findsNothing);
    await _reveal(tester, _summaryButton);
    expect(tester.widget<FilledButton>(_summaryButton).onPressed, isNull);
    newAccount.complete(clean);
    await tester.pumpAndSettle();
    await _reveal(tester, _filesButton);
    expect(find.text('포함 정보: 운동·활동'), findsOneWidget);
    await tester.tap(_filesButton);
    await tester.pumpAndSettle();
    expect(share.files.single, same(clean));
    expect(share.files.single.files.first.content, clean.details);
    expect(share.files.single.details, isNot(contains('A 계정')));
  });

  testWidgets('기존 문서가 있는 계정 전환에서 즉시 공유를 막고 이전 공유 결과도 숨긴다', (tester) async {
    final newAccount = Completer<ActivityExportDocument>();
    final pendingShare = Completer<ActivityShareOutcome>();
    var accountChanged = false;
    final export = _ExportService((_) => accountChanged
        ? newAccount.future
        : Future.value(_document(title: '이전 계정 기록')));
    final share = _ShareService()..respond = () => pendingShare.future;
    final container = await _pumpScreen(tester, export: export, share: share);
    await tester.pumpAndSettle();
    await _reveal(tester, find.byKey(const Key('activityExportNutrition')));
    expect(
        tester
            .widget<SwitchListTile>(
                find.byKey(const Key('activityExportNutrition')))
            .value,
        isTrue);
    await _reveal(tester, find.byKey(const Key('activityExportBodyProfile')));
    await tester.tap(find.byKey(const Key('activityExportBodyProfile')));
    await tester.pumpAndSettle();
    await _reveal(tester, _summaryButton);
    await tester.tap(_summaryButton);
    await tester.pump();
    accountChanged = true;
    container.read(_accountProvider.notifier).state =
        const _Identity('account-b');
    await tester.pump();
    expect(find.text('이전 계정 기록'), findsNothing);
    expect(tester.widget<FilledButton>(_summaryButton).onPressed, isNull);
    expect(export.options.last.includeNutrition, isFalse);
    expect(export.options.last.includeBodyProfile, isFalse);
    for (final field in [
      'activityExportNutrition',
      'activityExportRecordedWeights',
      'activityExportBodyProfile'
    ]) {
      await _reveal(tester, find.byKey(Key(field)));
      final toggle = tester.widget<SwitchListTile>(find.byKey(Key(field)));
      expect(toggle.value, isFalse);
      expect(toggle.onChanged, isNull);
    }
    newAccount.complete(_document(title: '새 계정 기록'));
    await tester.pump();
    await _reveal(tester, _summaryButton);
    expect(tester.widget<FilledButton>(_summaryButton).onPressed, isNull);
    pendingShare.complete(ActivityShareOutcome.opened);
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    await _reveal(tester, _summaryButton);
    expect(tester.widget<FilledButton>(_summaryButton).onPressed, isNotNull);
  });

  testWidgets('기간 선택창이 열린 사이 계정이 바뀌면 이전 선택 결과를 무시한다', (tester) async {
    final export = _ExportService((_) async => _document());
    final container =
        await _pumpScreen(tester, export: export, share: _ShareService());
    await tester.pumpAndSettle();
    final originalStart = export.options.single.start;
    await tester.tap(find.text('기간 직접 선택'));
    await tester.pumpAndSettle();
    container.read(_accountProvider.notifier).state =
        const _Identity('account-b');
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(DateRangePickerDialog))).pop(
        DateTimeRange(start: DateTime(2025, 1, 1), end: DateTime(2025, 2, 1)));
    await tester.pumpAndSettle();
    expect(export.options, hasLength(2));
    expect(export.options.last.start, originalStart);
  });

  testWidgets('최대 366일 초과와 역순 기간은 조회와 공유를 막고 기간 수정으로 회복한다', (tester) async {
    final export = _ExportService((_) async => _document());
    await _pumpScreen(tester,
        export: export,
        share: _ShareService(),
        screen: ActivityExportScreen(
            initialStart: DateTime(2025, 1, 1),
            initialEnd: DateTime(2026, 1, 2)));
    await tester.pumpAndSettle();
    expect(export.options, isEmpty);
    await _reveal(tester, find.text('한 번에 최대 366일까지 선택할 수 있어요.'));
    await _reveal(tester, _summaryButton);
    expect(tester.widget<FilledButton>(_summaryButton).onPressed, isNull);
    await _reveal(tester, find.text('최근 7일'));
    await tester.tap(find.text('최근 7일'));
    await tester.pumpAndSettle();
    expect(export.options, hasLength(1));

    await _pumpScreen(tester,
        export: export,
        share: _ShareService(),
        screen: ActivityExportScreen(
            key: const ValueKey('reversed'),
            initialStart: DateTime(2026, 12, 4),
            initialEnd: DateTime(2026, 12, 3)));
    await tester.pumpAndSettle();
    await _reveal(tester, find.text('시작일은 종료일보다 늦을 수 없어요.'));
    expect(export.options, hasLength(1));
  });

  testWidgets('불러오기 실패는 재시도로 회복하고 계획만 있는 빈 문서는 공유하지 않는다', (tester) async {
    var calls = 0;
    final export = _ExportService((_) async {
      if (++calls == 1) throw StateError('read failed');
      return _document(empty: true);
    });
    final share = _ShareService();
    await _pumpScreen(tester, export: export, share: share);
    await tester.pumpAndSettle();
    await _reveal(tester, find.text('기록 다시 불러오기'));
    await tester.tap(find.text('기록 다시 불러오기'));
    await tester.pumpAndSettle();
    await _reveal(tester, _summaryButton);
    expect(find.text('선택한 기간에 공유할 운동·식단 기록이 없어요.'), findsOneWidget);
    expect(tester.widget<FilledButton>(_summaryButton).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(_filesButton).onPressed, isNull);
    expect(share.summaries, isEmpty);
  });

  testWidgets('상세 미리보기만 자르고 공유 파일은 전체 내용을 보존한다', (tester) async {
    final details = '${'기록 ' * 3000}끝까지 보존된 상세 기록';
    final document = _document(details: details);
    final export = _ExportService((_) async => document);
    final share = _ShareService();
    await _pumpScreen(tester, export: export, share: share);
    await tester.pumpAndSettle();
    await _reveal(tester, _filesButton);
    await tester.tap(_filesButton);
    await tester.pumpAndSettle();
    expect(share.files.single.files.first.content, details);
    await _reveal(tester, find.text('상세 TXT 미리보기'));
    await tester.tap(find.text('상세 TXT 미리보기'));
    await tester.pumpAndSettle();
    expect(find.text('미리보기는 앞부분만 표시해요. 공유 파일에는 전체 기록이 들어갑니다.'), findsOneWidget);
    final previews =
        tester.widgetList<SelectableText>(find.byType(SelectableText));
    expect(
        previews.any((text) => text.data?.contains('끝까지 보존된 상세 기록') ?? false),
        isFalse);
    expect(previews.any((text) => text.data?.runes.length == 8000), isTrue);
  });

  testWidgets('320px와 두 배 글자에서 기간·민감정보·공유 버튼을 줄바꿈한다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final export = _ExportService((_) async =>
        _document(title: '아주 긴 제목의 운동과 식단 활동 기록 2026-11-28부터 2026-12-04까지'));
    await _pumpScreen(tester,
        export: export, share: _ShareService(), textScale: 2);
    await tester.pumpAndSettle();
    await _reveal(tester, find.byKey(const Key('activityExportBodyProfile')));
    expect(tester.takeException(), isNull);
    await _reveal(tester, _filesButton);
    expect(tester.takeException(), isNull);
    expect(find.text('상세 파일 공유'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(_filesButton).onPressed, isNotNull);
  });
  testWidgets('세트 중량과 식단은 각각 끄고 신체 프로필은 제외한 채 최신 글을 공유한다', (tester) async {
    final export = _ExportService((options) async => _document(
          summary:
              '${options.includeRecordedWeights ? '1세트 60kg × 10회' : '1세트 중량 제외 × 10회'}'
              '${options.includeNutrition ? ' · 점심 현미밥 225kcal' : ''}',
        ));
    final share = _ShareService();
    await _pumpScreen(tester, export: export, share: share);
    await tester.pumpAndSettle();
    await _reveal(
        tester, find.byKey(const Key('activityExportRecordedWeights')));
    await tester.tap(find.byKey(const Key('activityExportRecordedWeights')));
    await tester.pumpAndSettle();
    expect(export.options.last.includeRecordedWeights, isFalse);
    expect(export.options.last.includeNutrition, isTrue);
    expect(export.options.last.includeBodyProfile, isFalse);
    await _reveal(tester, _summaryButton);
    await tester.tap(_summaryButton);
    await tester.pumpAndSettle();
    expect(share.summaries.last.summary, isNot(contains('60kg')));
    expect(share.summaries.last.summary, contains('현미밥 225kcal'));
    await _reveal(tester, find.byKey(const Key('activityExportNutrition')));
    await tester.tap(find.byKey(const Key('activityExportNutrition')));
    await tester.pumpAndSettle();
    await _reveal(tester, _summaryButton);
    await tester.tap(_summaryButton);
    await tester.pumpAndSettle();
    expect(share.summaries.last.summary, isNot(contains('현미밥')));
    expect(share.summaries.last.summary, contains('× 10회'));
  });
}
