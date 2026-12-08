import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/repository_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../workout_review/domain/session_review.dart';
import '../application/activity_export_service.dart';
import '../application/activity_share_service.dart';
import '../domain/activity_export.dart';

class ActivityExportScreen extends ConsumerStatefulWidget {
  const ActivityExportScreen({
    super.key,
    this.initialStart,
    this.initialEnd,
    this.review,
    this.reviewOwnerId,
  });

  final DateTime? initialStart;
  final DateTime? initialEnd;
  final SessionReview? review;
  final String? reviewOwnerId;

  @override
  ConsumerState<ActivityExportScreen> createState() =>
      _ActivityExportScreenState();
}

class _ActivityExportScreenState extends ConsumerState<ActivityExportScreen> {
  static const _previewCharacterLimit = 8000;
  late DateTime _start;
  late DateTime _end;
  late String _userId;
  SessionReview? _review;
  bool _reviewInvalidated = false;
  bool _includeNutrition = true;
  bool _includeRecordedWeights = true;
  bool _includeBodyProfile = false;
  bool _generating = true;
  bool _sharing = false;
  bool _pickingDates = false;
  int _generation = 0;
  int _shareRequest = 0;
  ActivityExportDocument? _document;
  String? _generationError;
  String? _shareError;

  @override
  void initState() {
    super.initState();
    _setInitialDates();
    _userId = ref.read(userIdentityProvider).userId;
    _reviewInvalidated =
        widget.reviewOwnerId != null && widget.reviewOwnerId != _userId;
    _review = _reviewInvalidated ? null : widget.review;
    ref.listenManual<String>(
      userIdentityProvider.select((identity) => identity.userId),
      (_, userId) => _changeAccount(userId),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _generate();
    });
  }

  @override
  void didUpdateWidget(covariant ActivityExportScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final datesChanged = oldWidget.initialStart != widget.initialStart ||
        oldWidget.initialEnd != widget.initialEnd;
    final reviewChanged = oldWidget.review != widget.review;
    final ownerChanged = oldWidget.reviewOwnerId != widget.reviewOwnerId;
    final ownerMismatch =
        widget.reviewOwnerId != null && widget.reviewOwnerId != _userId;
    if (!datesChanged && !reviewChanged && !ownerChanged && !ownerMismatch) {
      return;
    }
    if (datesChanged) _setInitialDates();
    if (ownerChanged || ownerMismatch) {
      _review = null;
      _reviewInvalidated = true;
    } else if (reviewChanged && !_reviewInvalidated) {
      _review = widget.review;
    }
    _generate();
  }

  void _setInitialDates() {
    _end = DateUtils.dateOnly(widget.initialEnd ?? DateTime.now());
    _start = DateUtils.dateOnly(
        widget.initialStart ?? DateTime(_end.year, _end.month, _end.day - 6));
  }

  void _changeAccount(String userId) {
    if (!mounted || userId == _userId) return;
    // A review passed by the previous screen belongs to the original account.
    // Never reuse it after an account switch, even if that account returns.
    setState(() {
      _userId = userId;
      _review = null;
      _reviewInvalidated = true;
      _includeNutrition = false;
      _includeRecordedWeights = false;
      _includeBodyProfile = false;
      _generation++;
      _shareRequest++;
      _document = null;
      _generationError = null;
      _shareError = null;
    });
    _generate();
  }

  int get _dayCount =>
      DateTime.utc(_end.year, _end.month, _end.day)
          .difference(DateTime.utc(_start.year, _start.month, _start.day))
          .inDays +
      1;

  String? get _rangeError {
    if (_dayCount <= 0) return '시작일은 종료일보다 늦을 수 없어요.';
    if (_dayCount > 366) return '한 번에 최대 366일까지 선택할 수 있어요.';
    return null;
  }

  bool _isCurrent(int request, String userId) =>
      mounted &&
      request == _generation &&
      _userId == userId &&
      ref.read(userIdentityProvider).userId == userId;

  Future<void> _generate() async {
    final request = ++_generation;
    final userId = _userId;
    final error = _rangeError;
    setState(() {
      _document = null;
      _shareError = null;
      _generationError = error;
      _generating = error == null;
    });
    if (error != null) return;
    final options = ActivityExportOptions(
      start: _start,
      end: _end,
      includeNutrition: _includeNutrition,
      includeRecordedWeights: _includeRecordedWeights,
      includeBodyProfile: _includeBodyProfile,
      review: _review,
    );
    try {
      final document =
          await ref.read(activityExportServiceProvider).generate(options);
      if (!_isCurrent(request, userId)) return;
      setState(() {
        _document = document;
        _generating = false;
      });
    } catch (_) {
      if (!_isCurrent(request, userId)) return;
      setState(() {
        _generationError = '기록을 불러오지 못했어요. 다시 시도해 주세요.';
        _generating = false;
      });
    }
  }

  void _changeOptions(VoidCallback change) {
    if (_sharing || _pickingDates) return;
    setState(change);
    _generate();
  }

  void _selectRecentDays(int days) => _changeOptions(() {
        _end = DateUtils.dateOnly(DateTime.now());
        _start = DateTime(_end.year, _end.month, _end.day - days + 1);
      });

  Future<void> _pickDates() async {
    if (_sharing || _pickingDates) return;
    final userId = _userId;
    final request = _generation;
    final firstDate = DateTime(1900);
    final lastDate = DateTime(2200, 12, 31);
    final validInitialRange = _rangeError == null &&
        !_start.isBefore(firstDate) &&
        !_end.isAfter(lastDate);
    setState(() => _pickingDates = true);
    try {
      final range = await showDateRangePicker(
        context: context,
        firstDate: firstDate,
        lastDate: lastDate,
        initialDateRange:
            validInitialRange ? DateTimeRange(start: _start, end: _end) : null,
        helpText: '공유할 기간 선택 (최대 366일)',
        saveText: '적용',
        cancelText: '취소',
        fieldStartLabelText: '시작일',
        fieldEndLabelText: '종료일',
      );
      if (!_isCurrent(request, userId) || range == null) return;
      setState(() {
        _start = DateUtils.dateOnly(range.start);
        _end = DateUtils.dateOnly(range.end);
      });
      _generate();
    } finally {
      if (mounted) setState(() => _pickingDates = false);
    }
  }

  Future<void> _share(bool files, BuildContext buttonContext) async {
    final document = _document;
    if (_sharing || _generating || document == null || !document.hasRecords) {
      return;
    }
    final userId = ref.read(userIdentityProvider).userId;
    if (userId != _userId) {
      _changeAccount(userId);
      return;
    }
    final request = ++_shareRequest;
    final generation = _generation;
    final box = buttonContext.findRenderObject();
    final origin = box is RenderBox && box.hasSize && !box.size.isEmpty
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
    setState(() {
      _sharing = true;
      _shareError = null;
    });
    try {
      final service = ref.read(activityShareServiceProvider);
      final result = files
          ? await service.shareFiles(document, origin: origin)
          : await service.shareSummary(document, origin: origin);
      if (!mounted ||
          !_isCurrent(generation, userId) ||
          request != _shareRequest) {
        return;
      }
      switch (result) {
        case ActivityShareOutcome.opened:
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('공유할 앱 선택창을 열었어요.')),
          );
        case ActivityShareOutcome.dismissed:
          break;
        case ActivityShareOutcome.unavailable:
          setState(
              () => _shareError = '이 기기에서 공유를 시작할 수 없어요. 아래 버튼으로 다시 시도해 주세요.');
      }
    } catch (_) {
      if (!_isCurrent(generation, userId) || request != _shareRequest) return;
      setState(() => _shareError = '공유를 시작하지 못했어요. 아래 버튼으로 다시 시도해 주세요.');
    } finally {
      // Keep controls locked until this native request finishes, including when
      // the account changed while the system share sheet was open.
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final document = _document;
    final controlsEnabled = !_sharing && !_pickingDates;
    final canShare = !_sharing &&
        !_generating &&
        !_pickingDates &&
        document != null &&
        document.hasRecords;
    return Scaffold(
      appBar: AppBar(title: const Text('활동 기록 공유')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('공유할 기록을 확인해 주세요',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text('기간을 고르고 요약 글이나 상세 파일을 다른 앱으로 보낼 수 있어요.'),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('공유 기간',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: controlsEnabled
                              ? () => _selectRecentDays(7)
                              : null,
                          child: const Text('최근 7일'),
                        ),
                        OutlinedButton(
                          onPressed: controlsEnabled
                              ? () => _selectRecentDays(30)
                              : null,
                          child: const Text('최근 30일'),
                        ),
                        OutlinedButton.icon(
                          onPressed: controlsEnabled ? _pickDates : null,
                          icon: const Icon(Icons.date_range),
                          label: const Text('기간 직접 선택'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text('${_date(_start)} ~ ${_date(_end)}',
                        key: const Key('activityExportDateRange')),
                    if (_dayCount > 0) Text('양 끝 날짜 포함 $_dayCount일 · 최대 366일'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                      child: Text('공유에 포함할 정보'),
                    ),
                    SwitchListTile(
                      key: const Key('activityExportRecordedWeights'),
                      value: _includeRecordedWeights,
                      onChanged: controlsEnabled
                          ? (value) => _changeOptions(
                              () => _includeRecordedWeights = value)
                          : null,
                      title: const Text('세트별 중량 포함'),
                      subtitle: const Text(
                          '저장한 무게·횟수를 공유해요. 맨몸·이전 기록의 중량에는 체중이 포함될 수 있어요.'),
                    ),
                    SwitchListTile(
                      key: const Key('activityExportNutrition'),
                      value: _includeNutrition,
                      onChanged: controlsEnabled
                          ? (value) =>
                              _changeOptions(() => _includeNutrition = value)
                          : null,
                      title: const Text('식단 기록 포함'),
                      subtitle: const Text('음식·섭취량·열량과 현재 열량 목표'),
                      isThreeLine: false,
                    ),
                    SwitchListTile(
                      key: const Key('activityExportBodyProfile'),
                      value: _includeBodyProfile,
                      onChanged: controlsEnabled
                          ? (value) =>
                              _changeOptions(() => _includeBodyProfile = value)
                          : null,
                      title: const Text('신체 정보 포함'),
                      subtitle: const Text('현재 체중·근육량. 운동 세트의 중량과 별도로 선택해요.'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (_generating)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Column(children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text('공유할 기록을 불러오고 있어요.'),
                ]),
              ),
            if (_generationError != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(_generationError!),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: controlsEnabled ? _generate : null,
                        child: const Text('기록 다시 불러오기'),
                      ),
                    ],
                  ),
                ),
              ),
            if (document != null) ...[
              _documentPreview(document),
              const SizedBox(height: 16),
            ],
            if (_shareError != null) ...[
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(_shareError!),
                ),
              ),
            ],
            if (_sharing) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
              const Text('다른 앱에 연결하는 중이에요.'),
              const SizedBox(height: 12),
            ],
            Builder(
              builder: (buttonContext) => FilledButton.icon(
                key: const Key('activityExportShareSummary'),
                onPressed: canShare ? () => _share(false, buttonContext) : null,
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.primaryBlue,
                  padding: const EdgeInsets.all(16),
                ),
                icon: const Icon(Icons.share_outlined),
                label: const Text('기록 글 공유', textAlign: TextAlign.center),
              ),
            ),
            const SizedBox(height: 8),
            Builder(
              builder: (buttonContext) => OutlinedButton.icon(
                key: const Key('activityExportShareFiles'),
                onPressed: canShare ? () => _share(true, buttonContext) : null,
                style:
                    OutlinedButton.styleFrom(padding: const EdgeInsets.all(16)),
                icon: const Icon(Icons.attach_file),
                label: const Text('상세 파일 공유', textAlign: TextAlign.center),
              ),
            ),
            const SizedBox(height: 8),
            const Text('공유 버튼을 누르면 앱 선택창이 열립니다. 보낼 앱과 받을 사람은 그곳에서 선택해 주세요.'),
          ],
        ),
      ),
    );
  }

  Widget _documentPreview(ActivityExportDocument document) {
    final preview = String.fromCharCodes(
        document.details.runes.take(_previewCharacterLimit));
    final shortened = preview.length < document.details.length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(document.title,
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Text(
              '포함 정보: 운동·활동${_includeRecordedWeights ? ' · 세트 중량' : ''}${_includeNutrition ? ' · 식단' : ''}${_includeBodyProfile ? ' · 신체 정보' : ''}',
              key: const Key('activityExportIncludedFields'),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _count('근력', '${document.strengthSetCount}세트'),
                _count('유산소', '${document.cardioRecordCount}건'),
                _count('저장 계획', '${document.planDayCount}일'),
                if (_includeNutrition)
                  _count('식단', '${document.foodRecordCount}건'),
              ],
            ),
            const SizedBox(height: 16),
            Text('요약 글 미리보기', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            SelectableText(document.summary),
            if (!document.hasRecords) ...[
              const SizedBox(height: 16),
              const Text('선택한 기간에 공유할 운동·식단 기록이 없어요.'),
              const SizedBox(height: 4),
              const Text('기간을 바꾸거나 식단 포함 여부를 확인해 주세요.'),
            ],
            const SizedBox(height: 8),
            ExpansionTile(
              key: ValueKey(document),
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 12),
              title: const Text('상세 TXT 미리보기'),
              children: [
                if (shortened)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Text('미리보기는 앞부분만 표시해요. 공유 파일에는 전체 기록이 들어갑니다.'),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: SelectableText(preview),
                ),
              ],
            ),
            Text('상세 파일: ${document.files.map((file) => file.name).join(', ')}',
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

  Widget _count(String label, String value) => DecoratedBox(
        decoration: BoxDecoration(
          color: AppTheme.primaryBlue.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Text('$label $value'),
        ),
      );

  static String _date(DateTime date) =>
      '${date.year}.${date.month.toString().padLeft(2, '0')}.${date.day.toString().padLeft(2, '0')}';
}
