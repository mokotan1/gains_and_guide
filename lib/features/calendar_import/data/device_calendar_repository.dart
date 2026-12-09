import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/device_calendar.dart';

enum DeviceCalendarErrorCode {
  permissionDenied,
  unsupported,
  invalidArguments,
  sourceUnavailable,
  tooManyEvents,
  queryFailed,
  cancelled,
  permissionRequestInProgress,
  invalidResponse,
}

class DeviceCalendarException implements Exception {
  final DeviceCalendarErrorCode code;
  final String message;

  const DeviceCalendarException(this.code, this.message);

  @override
  String toString() => 'DeviceCalendarException(${code.name}): $message';
}

/// Read-only access to calendars already synced to an Android device.
///
/// Permission is requested only by [requestPermission], which the UI must call
/// from an explicit user action. No method writes to an external calendar.
class DeviceCalendarRepository {
  static const channelName = 'gains_and_guide/device_calendar';
  static const maxRange = Duration(days: 93);
  static const maxEvents = 500;

  final MethodChannel _channel;
  final TargetPlatform? _platform;

  DeviceCalendarRepository({
    MethodChannel channel = const MethodChannel(channelName),
    TargetPlatform? platform,
  })  : _channel = channel,
        _platform = platform;

  bool get isSupported =>
      !kIsWeb && (_platform ?? defaultTargetPlatform) == TargetPlatform.android;

  Future<bool> hasPermission() async {
    if (!isSupported) return false;
    return _boolean(await _invoke('hasPermission'));
  }

  Future<bool> requestPermission() async =>
      _boolean(await _invoke('requestPermission'));

  Future<List<DeviceCalendarSource>> listCalendars() async {
    await _ensurePermission();
    final values = _list(await _invoke('listCalendars'));
    try {
      return List.unmodifiable(
          values.map((value) => DeviceCalendarSource.fromNative(_map(value))));
    } on FormatException {
      throw _invalidResponse;
    }
  }

  /// Returns occurrences overlapping [start, endExclusive]. All-day occurrences
  /// overlap the corresponding local calendar dates rather than shifted UTC days.
  Future<List<DeviceCalendarEvent>> listEvents({
    required String calendarId,
    required DateTime start,
    required DateTime endExclusive,
  }) async {
    if (calendarId.trim().isEmpty ||
        !endExclusive.isAfter(start) ||
        endExclusive.difference(start) > maxRange) {
      throw const DeviceCalendarException(
        DeviceCalendarErrorCode.invalidArguments,
        'Select a calendar and a range of at most 93 days.',
      );
    }
    await _ensurePermission();
    final localStart = start.toLocal();
    final localEnd = endExclusive.toLocal();
    final allDayStart =
        DateTime.utc(localStart.year, localStart.month, localStart.day);
    var allDayEnd = DateTime.utc(localEnd.year, localEnd.month, localEnd.day);
    if (localEnd.hour != 0 ||
        localEnd.minute != 0 ||
        localEnd.second != 0 ||
        localEnd.millisecond != 0 ||
        localEnd.microsecond != 0) {
      allDayEnd = allDayEnd.add(const Duration(days: 1));
    }
    final values = _list(await _invoke('listEvents', {
      'calendarId': calendarId,
      'startMillis': start.millisecondsSinceEpoch,
      'endMillis': endExclusive.millisecondsSinceEpoch,
      'allDayStartMillis': allDayStart.millisecondsSinceEpoch,
      'allDayEndMillis': allDayEnd.millisecondsSinceEpoch,
    }));
    if (values.length > maxEvents) {
      throw const DeviceCalendarException(
        DeviceCalendarErrorCode.tooManyEvents,
        'Select a shorter range with at most 500 events.',
      );
    }
    try {
      final events = values
          .map((value) => DeviceCalendarEvent.fromNative(_map(value)))
          .toList(growable: false);
      if (events.any((event) => event.calendarId != calendarId)) {
        throw _invalidResponse;
      }
      return List.unmodifiable(events);
    } on FormatException {
      throw _invalidResponse;
    }
  }

  Future<void> openSettings() async {
    await _invoke('openSettings');
  }

  Future<void> _ensurePermission() async {
    _ensureSupported();
    if (!await hasPermission()) {
      throw const DeviceCalendarException(
        DeviceCalendarErrorCode.permissionDenied,
        'Calendar read permission is required.',
      );
    }
  }

  void _ensureSupported() {
    if (!isSupported) {
      throw const DeviceCalendarException(
        DeviceCalendarErrorCode.unsupported,
        'Device calendars are available on Android only.',
      );
    }
  }

  Future<Object?> _invoke(String method, [Map<String, Object?>? args]) async {
    _ensureSupported();
    try {
      return await _channel.invokeMethod<Object?>(method, args);
    } on MissingPluginException {
      throw const DeviceCalendarException(
        DeviceCalendarErrorCode.unsupported,
        'Device calendar support is unavailable in this app installation.',
      );
    } on PlatformException catch (error) {
      final code = switch (error.code) {
        'permission_denied' => DeviceCalendarErrorCode.permissionDenied,
        'unsupported' => DeviceCalendarErrorCode.unsupported,
        'invalid_arguments' => DeviceCalendarErrorCode.invalidArguments,
        'source_unavailable' => DeviceCalendarErrorCode.sourceUnavailable,
        'too_many_events' => DeviceCalendarErrorCode.tooManyEvents,
        'cancelled' => DeviceCalendarErrorCode.cancelled,
        'permission_request_in_progress' =>
          DeviceCalendarErrorCode.permissionRequestInProgress,
        _ => DeviceCalendarErrorCode.queryFailed,
      };
      throw DeviceCalendarException(code, 'Device calendar operation failed.');
    }
  }
}

const _invalidResponse = DeviceCalendarException(
  DeviceCalendarErrorCode.invalidResponse,
  'The device returned invalid calendar data.',
);

bool _boolean(Object? value) {
  if (value is! bool) throw _invalidResponse;
  return value;
}

List<Object?> _list(Object? value) {
  if (value is! List) throw _invalidResponse;
  return value.cast<Object?>();
}

Map<Object?, Object?> _map(Object? value) {
  if (value is! Map) throw const FormatException('Invalid calendar record.');
  return value.cast<Object?, Object?>();
}
