import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/calendar_import/domain/device_calendar.dart';

void main() {
  test('recurring occurrences sharing event ID have independent source keys',
      () {
    final first = DeviceCalendarEvent.fromNative(_event());
    final next = DeviceCalendarEvent.fromNative(_event(
      start: DateTime.utc(2026, 12, 8, 10),
      end: DateTime.utc(2026, 12, 8, 11),
    ));
    expect(first.id, next.id);
    expect(first.sourceKey, isNot(next.sourceKey));
    expect(first.sourceKey, contains(':10:42:'));
    expect(first.sourceKey, isNot(contains(first.title)));
  });

  test(
      'different calendars do not collide even with matching event ID and time',
      () {
    final first = DeviceCalendarEvent.fromNative(_event());
    final other =
        DeviceCalendarEvent.fromNative({..._event(), 'calendarId': '11'});
    expect(first.sourceKey, isNot(other.sourceKey));
  });

  test('all-day dates retain UTC calendar day and exclusive multi-day end', () {
    final event = DeviceCalendarEvent.fromNative(_event(
      allDay: true,
      start: DateTime.utc(2026, 12, 1),
      end: DateTime.utc(2026, 12, 3),
    ));
    expect(event.start.isUtc, isTrue);
    expect(event.end.isUtc, isTrue);
    expect(event.dateKey, '2026-12-01');
    expect(event.end, DateTime.utc(2026, 12, 3));
    expect(event.end.difference(event.start), const Duration(days: 2));
  });

  test('timed events convert instants to device local time for their date key',
      () {
    final instant = DateTime.utc(2026, 12, 1, 23, 30);
    final event = DeviceCalendarEvent.fromNative(_event(
      start: instant,
      end: instant.add(const Duration(hours: 2)),
    ));
    expect(event.start.isUtc, isFalse);
    expect(event.start.millisecondsSinceEpoch, instant.millisecondsSinceEpoch);
    expect(event.dateKey, _date(instant.toLocal()));
    expect(event.end.difference(event.start), const Duration(hours: 2));
  });

  test('cross-midnight events keep the start date, duration and next-day end',
      () {
    final localStart = DateTime(2026, 12, 1, 23, 30);
    final localEnd = DateTime(2026, 12, 2, 1, 30);
    final event = DeviceCalendarEvent.fromNative(
        _event(start: localStart, end: localEnd));
    expect(event.dateKey, '2026-12-01');
    expect(event.end.day, 2);
    expect(event.end.hour, 1);
  });

  test('timestamps, flags, IDs and duration are validated', () {
    for (final invalid in [
      {..._event(), 'startMillis': '1796119200000'},
      {..._event(), 'startMillis': 9000000000000000},
      {..._event(), 'allDay': 1},
      {..._event(), 'id': ''},
      {..._event(), 'calendarId': null},
      {..._event(), 'endMillis': _event()['startMillis']},
      {..._event(), 'title': null},
      {..._event(), 'description': 3},
      {..._event(), 'allDay': true},
    ]) {
      expect(
          () => DeviceCalendarEvent.fromNative(invalid), throwsFormatException);
    }
  });

  test('calendar metadata validates account type and visibility', () {
    final valid = {
      'id': '10',
      'name': '휴대전화',
      'accountName': null,
      'isVisible': false,
    };
    expect(DeviceCalendarSource.fromNative(valid).isVisible, isFalse);
    expect(() => DeviceCalendarSource.fromNative({...valid, 'accountName': 7}),
        throwsFormatException);
    expect(() => DeviceCalendarSource.fromNative({...valid, 'isVisible': 0}),
        throwsFormatException);
  });
}

Map<String, Object?> _event({
  DateTime? start,
  DateTime? end,
  bool allDay = false,
}) =>
    {
      'id': '42',
      'calendarId': '10',
      'title': '스쿼트 3x5 80kg',
      'description': '워밍업 후 본세트',
      'startMillis':
          (start ?? DateTime.utc(2026, 12, 1, 10)).millisecondsSinceEpoch,
      'endMillis':
          (end ?? DateTime.utc(2026, 12, 1, 11)).millisecondsSinceEpoch,
      'allDay': allDay,
    };

String _date(DateTime value) => '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';
