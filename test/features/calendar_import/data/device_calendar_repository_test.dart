import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/calendar_import/data/device_calendar_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(DeviceCalendarRepository.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late DeviceCalendarRepository repository;
  late List<MethodCall> calls;

  setUp(() {
    repository = DeviceCalendarRepository(
      channel: channel,
      platform: TargetPlatform.android,
    );
    calls = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'hasPermission' => true,
        'listCalendars' => [
            {
              'id': '10',
              'name': '삼성 캘린더',
              'accountName': null,
              'isVisible': true,
            },
            {
              'id': '11',
              'name': '운동',
              'accountName': 'athlete@example.com',
              'isVisible': false,
            },
          ],
        'listEvents' => <Object?>[],
        'requestPermission' => false,
        _ => null,
      };
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('permission check never requests permission', () async {
    expect(await repository.hasPermission(), isTrue);
    expect(calls.map((call) => call.method), ['hasPermission']);
  });

  test('explicit permission request preserves denial without throwing',
      () async {
    expect(await repository.requestPermission(), isFalse);
    expect(calls.map((call) => call.method), ['requestPermission']);
  });

  test('denial prevents calendar query and does not prompt', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return false;
    });

    await expectLater(
      repository.listCalendars(),
      throwsA(_code(DeviceCalendarErrorCode.permissionDenied)),
    );
    await expectLater(
      repository.listEvents(
        calendarId: '10',
        start: DateTime(2026, 12, 1),
        endExclusive: DateTime(2026, 12, 2),
      ),
      throwsA(_code(DeviceCalendarErrorCode.permissionDenied)),
    );
    expect(
        calls.map((call) => call.method), ['hasPermission', 'hasPermission']);
  });

  test('lists visible and hidden locally available calendars', () async {
    final result = await repository.listCalendars();
    expect(result, hasLength(2));
    expect(result.first.id, '10');
    expect(result.first.name, '삼성 캘린더');
    expect(result.first.accountName, isNull);
    expect(result.first.isVisible, isTrue);
    expect(result.last.accountName, 'athlete@example.com');
    expect(result.last.isVisible, isFalse);
    expect(
        calls.map((call) => call.method), ['hasPermission', 'listCalendars']);
  });

  test('query passes selected calendar, time instants and UTC date boundaries',
      () async {
    final start = DateTime(2026, 12, 1);
    final end = DateTime(2026, 12, 3);
    expect(
      await repository.listEvents(
        calendarId: '11',
        start: start,
        endExclusive: end,
      ),
      isEmpty,
    );
    final args = calls.last.arguments as Map;
    expect(args['calendarId'], '11');
    expect(args['startMillis'], start.millisecondsSinceEpoch);
    expect(args['endMillis'], end.millisecondsSinceEpoch);
    expect(args['allDayStartMillis'],
        DateTime.utc(2026, 12, 1).millisecondsSinceEpoch);
    expect(args['allDayEndMillis'],
        DateTime.utc(2026, 12, 3).millisecondsSinceEpoch);
    expect(calls.any((call) => call.method == 'requestPermission'), isFalse);
  });

  test('partial final local day includes its all-day event', () async {
    await repository.listEvents(
      calendarId: '10',
      start: DateTime(2026, 12, 1, 12),
      endExclusive: DateTime(2026, 12, 3, 12),
    );
    final args = calls.last.arguments as Map;
    expect(args['allDayEndMillis'],
        DateTime.utc(2026, 12, 4).millisecondsSinceEpoch);
  });

  test('invalid and excessive date ranges never query or request permission',
      () async {
    final start = DateTime(2026, 12, 1);
    for (final end in [
      start,
      start.subtract(const Duration(days: 1)),
      start.add(const Duration(days: 94)),
    ]) {
      await expectLater(
        repository.listEvents(
          calendarId: '10',
          start: start,
          endExclusive: end,
        ),
        throwsA(_code(DeviceCalendarErrorCode.invalidArguments)),
      );
    }
    await expectLater(
      repository.listEvents(
        calendarId: ' ',
        start: start,
        endExclusive: start.add(const Duration(days: 1)),
      ),
      throwsA(_code(DeviceCalendarErrorCode.invalidArguments)),
    );
    expect(calls, isEmpty);
  });

  test('revoked permission and native errors have typed safe failures',
      () async {
    for (final error in {
      'permission_denied': DeviceCalendarErrorCode.permissionDenied,
      'source_unavailable': DeviceCalendarErrorCode.sourceUnavailable,
      'too_many_events': DeviceCalendarErrorCode.tooManyEvents,
      'query_failed': DeviceCalendarErrorCode.queryFailed,
      'cancelled': DeviceCalendarErrorCode.cancelled,
      'permission_request_in_progress':
          DeviceCalendarErrorCode.permissionRequestInProgress,
    }.entries) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: error.key, message: 'private event text');
      });
      await expectLater(
        repository.requestPermission(),
        throwsA(_code(error.value).having(
          (error) => error.message,
          'safe message',
          isNot(contains('private event text')),
        )),
      );
    }
  });

  test('unsupported platforms never invoke Android channel', () async {
    final other = DeviceCalendarRepository(
      channel: channel,
      platform: TargetPlatform.iOS,
    );
    expect(await other.hasPermission(), isFalse);
    await expectLater(other.listCalendars(),
        throwsA(_code(DeviceCalendarErrorCode.unsupported)));
    await expectLater(other.requestPermission(),
        throwsA(_code(DeviceCalendarErrorCode.unsupported)));
    expect(calls, isEmpty);
  });

  test('older installation without native channel reports unsupported',
      () async {
    messenger.setMockMethodCallHandler(channel, null);
    await expectLater(repository.hasPermission(),
        throwsA(_code(DeviceCalendarErrorCode.unsupported)));
  });

  test('settings opens explicitly without checking or requesting permission',
      () async {
    await repository.openSettings();
    expect(calls.map((call) => call.method), ['openSettings']);
  });

  test('malformed native calendars are rejected', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'hasPermission') return true;
      return [
        {'id': '10', 'name': 'Calendar', 'isVisible': 'true'},
      ];
    });
    await expectLater(repository.listCalendars(),
        throwsA(_code(DeviceCalendarErrorCode.invalidResponse)));
  });

  test('events from an unselected source are rejected', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'hasPermission') return true;
      return [_event('20')];
    });
    await expectLater(
      repository.listEvents(
        calendarId: '10',
        start: DateTime(2026, 12, 1),
        endExclusive: DateTime(2026, 12, 2),
      ),
      throwsA(_code(DeviceCalendarErrorCode.invalidResponse)),
    );
  });

  test('over 500 events reports overflow rather than returning partial results',
      () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'hasPermission') return true;
      return List.generate(501, (_) => _event('10'));
    });
    await expectLater(
      repository.listEvents(
        calendarId: '10',
        start: DateTime(2026, 12, 1),
        endExclusive: DateTime(2026, 12, 2),
      ),
      throwsA(_code(DeviceCalendarErrorCode.tooManyEvents)),
    );
  });
}

TypeMatcher<DeviceCalendarException> _code(DeviceCalendarErrorCode code) =>
    isA<DeviceCalendarException>().having((error) => error.code, 'code', code);

Map<String, Object?> _event(String calendarId) => {
      'id': '1',
      'calendarId': calendarId,
      'title': '스쿼트 3x5 80kg',
      'description': '',
      'startMillis': DateTime.utc(2026, 12, 1, 10).millisecondsSinceEpoch,
      'endMillis': DateTime.utc(2026, 12, 1, 11).millisecondsSinceEpoch,
      'allDay': false,
    };
