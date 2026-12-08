/// A calendar exposed by Android's local Calendar Provider.
class DeviceCalendarSource {
  final String id;
  final String name;
  final String? accountName;
  final bool isVisible;

  const DeviceCalendarSource({
    required this.id,
    required this.name,
    this.accountName,
    required this.isVisible,
  });

  factory DeviceCalendarSource.fromNative(Map<Object?, Object?> value) {
    final accountName = value['accountName'];
    if (accountName != null && accountName is! String) {
      throw const FormatException('Invalid calendar account.');
    }
    return DeviceCalendarSource(
      id: _requiredId(value, 'id'),
      name: _requiredString(value, 'name'),
      accountName: accountName as String?,
      isVisible: _requiredBool(value, 'isVisible'),
    );
  }
}

/// One occurrence, including each expanded occurrence of a recurring event.
///
/// All-day boundaries are UTC dates (their end is exclusive), as specified by
/// Android Calendar Provider. Timed boundaries are converted to device local time.
class DeviceCalendarEvent {
  final String id;
  final String calendarId;
  final String title;
  final String description;
  final DateTime start;
  final DateTime end;
  final bool allDay;

  const DeviceCalendarEvent({
    required this.id,
    required this.calendarId,
    required this.title,
    required this.description,
    required this.start,
    required this.end,
    required this.allDay,
  });

  factory DeviceCalendarEvent.fromNative(Map<Object?, Object?> value) {
    final allDay = _requiredBool(value, 'allDay');
    final start = _timestamp(value, 'startMillis', allDay: allDay);
    final end = _timestamp(value, 'endMillis', allDay: allDay);
    if (!end.isAfter(start)) {
      throw const FormatException('Invalid calendar event duration.');
    }
    if (allDay && (!_isUtcMidnight(start) || !_isUtcMidnight(end))) {
      throw const FormatException('Invalid all-day calendar boundaries.');
    }
    return DeviceCalendarEvent(
      id: _requiredId(value, 'id'),
      calendarId: _requiredId(value, 'calendarId'),
      title: _requiredString(value, 'title'),
      description: _requiredString(value, 'description'),
      start: start,
      end: end,
      allDay: allDay,
    );
  }

  /// The occurrence instant distinguishes recurrences sharing a provider event ID.
  String get sourceKey => 'device-calendar:${Uri.encodeComponent(calendarId)}:'
      '${Uri.encodeComponent(id)}:${start.millisecondsSinceEpoch}';

  /// Never convert an all-day UTC date to the device time zone.
  String get dateKey {
    final date = allDay ? start.toUtc() : start.toLocal();
    return '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
  }
}

String _requiredId(Map<Object?, Object?> value, String key) {
  final id = _requiredString(value, key);
  if (id.trim().isEmpty) {
    throw const FormatException('Invalid calendar identifier.');
  }
  return id;
}

String _requiredString(Map<Object?, Object?> value, String key) {
  final result = value[key];
  if (result is! String) {
    throw const FormatException('Invalid calendar text.');
  }
  return result;
}

bool _requiredBool(Map<Object?, Object?> value, String key) {
  final result = value[key];
  if (result is! bool) {
    throw const FormatException('Invalid calendar flag.');
  }
  return result;
}

DateTime _timestamp(
  Map<Object?, Object?> value,
  String key, {
  required bool allDay,
}) {
  final millis = value[key];
  if (millis is! int) {
    throw const FormatException('Invalid calendar timestamp.');
  }
  try {
    final utc = DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
    return allDay ? utc : utc.toLocal();
  } on ArgumentError {
    throw const FormatException('Invalid calendar timestamp.');
  }
}

bool _isUtcMidnight(DateTime value) =>
    value.isUtc &&
    value.hour == 0 &&
    value.minute == 0 &&
    value.second == 0 &&
    value.millisecond == 0 &&
    value.microsecond == 0;
