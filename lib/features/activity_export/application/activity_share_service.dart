import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../domain/activity_export.dart';

enum ActivityShareOutcome { opened, dismissed, unavailable }

typedef ActivityShareInvoker = Future<ShareResult> Function(ShareParams params);

final activityShareServiceProvider = Provider<ActivityShareService>(
  (_) => ActivityShareService(),
);

/// Opens the operating system chooser. It never selects a recipient or uploads
/// records. A chooser result cannot prove delivery in the receiving app.
class ActivityShareService {
  ActivityShareService({ActivityShareInvoker? invoke})
      : _invoke = invoke ?? SharePlus.instance.share;

  final ActivityShareInvoker _invoke;
  bool _sharing = false;
  static const _saveChannel = MethodChannel('gains_and_guide/workout_export');

  Future<ActivityShareOutcome> shareWorkoutText(
    String text, {
    required String title,
    Rect? origin,
  }) =>
      _send(ShareParams(
        text: text,
        title: title,
        subject: title,
        sharePositionOrigin: origin,
      ));

  Future<ActivityShareOutcome> shareWorkoutCsv(
    ActivityExportFile file, {
    Rect? origin,
  }) =>
      _send(ShareParams(
        files: [XFile.fromData(_fileBytes(file), mimeType: file.mimeType)],
        fileNameOverrides: [file.name],
        sharePositionOrigin: origin,
      ));

  Future<bool> saveWorkoutCsv(ActivityExportFile file) async =>
      await _saveChannel.invokeMethod<bool>('saveCsv', {
        'name': file.name,
        'bytes': _fileBytes(file),
      }) ??
      false;

  static Uint8List _fileBytes(ActivityExportFile file) => Uint8List.fromList(
        utf8.encode(
          file.mimeType == 'text/csv' && !file.content.startsWith('\uFEFF')
              ? '\uFEFF${file.content}'
              : file.content,
        ),
      );

  Future<ActivityShareOutcome> shareSummary(
    ActivityExportDocument document, {
    Rect? origin,
  }) {
    _validate(document);
    return _send(ShareParams(
      text: document.summary,
      title: document.title,
      subject: document.title,
      sharePositionOrigin: origin,
    ));
  }

  Future<ActivityShareOutcome> shareFiles(
    ActivityExportDocument document, {
    Rect? origin,
  }) {
    _validate(document);
    if (document.files.isEmpty) throw StateError('공유할 상세 파일이 없습니다.');
    final names = <String>{};
    final files = <XFile>[];
    for (final file in document.files) {
      if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,159}$').hasMatch(file.name) ||
          !names.add(file.name)) {
        throw ArgumentError('공유 파일 이름을 확인해 주세요.');
      }
      files.add(XFile.fromData(_fileBytes(file), mimeType: file.mimeType));
    }
    // fromData files are materialized by share_plus in the application cache.
    // Overrides are necessary: XFile.name is ignored on native platforms.
    return _send(ShareParams(
      text: document.summary,
      title: document.title,
      subject: document.title,
      files: files,
      fileNameOverrides: document.files.map((file) => file.name).toList(),
      sharePositionOrigin: origin,
    ));
  }

  void _validate(ActivityExportDocument document) {
    if (!document.hasRecords || document.summary.trim().isEmpty) {
      throw StateError('공유할 운동이나 식단 기록이 없습니다.');
    }
  }

  Future<ActivityShareOutcome> _send(ShareParams params) async {
    if (_sharing) throw StateError('공유 창이 이미 열려 있습니다.');
    _sharing = true;
    try {
      final result = await _invoke(params);
      return switch (result.status) {
        ShareResultStatus.dismissed => ActivityShareOutcome.dismissed,
        // unavailable means the OS cannot report the chooser result, not that
        // sharing failed. Both outcomes remain distinct from confirmed delivery.
        ShareResultStatus.success ||
        ShareResultStatus.unavailable =>
          ActivityShareOutcome.opened,
      };
    } on MissingPluginException {
      return ActivityShareOutcome.unavailable;
    } on UnsupportedError {
      return ActivityShareOutcome.unavailable;
    } finally {
      _sharing = false;
    }
  }
}
