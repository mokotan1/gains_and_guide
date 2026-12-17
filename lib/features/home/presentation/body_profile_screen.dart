import 'package:flutter/material.dart';
import '../../workout_review/application/session_review_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/workout_remote_sync.dart';
import '../../../core/providers/repository_providers.dart';
import '../../../core/presentation/app_card.dart';
import '../../../core/theme/app_theme.dart';
import '../../nutrition/application/nutrition_providers.dart';
import '../../nutrition/domain/energy_budget.dart';
import '../../onboarding/presentation/onboarding_screen.dart';
import '../../weekly_report/application/weekly_activity_view.dart';
import '../../weekly_report/presentation/weekly_activity_settings.dart';
import '../../big3_competition/presentation/big3_competition_screen.dart';
import 'workout_history_screen.dart';
import '../../activity_export/presentation/activity_export_screen.dart';
import '../../calendar_import/presentation/calendar_import_screen.dart';

class BodyProfileScreen extends ConsumerStatefulWidget {
  const BodyProfileScreen({super.key});

  @override
  ConsumerState<BodyProfileScreen> createState() => _BodyProfileScreenState();
}

class _BodyProfileScreenState extends ConsumerState<BodyProfileScreen> {
  final _wController = TextEditingController();
  final _mController = TextEditingController();
  final _birthYearController = TextEditingController();
  final _calorieController = TextEditingController();
  final _deficitController = TextEditingController();
  IntakeTargetMode _targetMode = IntakeTargetMode.expenditureMinusDeficit;
  int _savedDeficit = 300;
  double _activityFactor = 1.3;
  bool _syncingHealth = false;
  bool _saving = false;
  bool _loading = true;
  bool _loadError = false;
  int _generation = 0;

  bool _current(int generation, String owner) =>
      mounted &&
      generation == _generation &&
      ref.read(userIdentityProvider).userId == owner;

  @override
  void dispose() {
    _wController.dispose();
    _mController.dispose();
    _birthYearController.dispose();
    _calorieController.dispose();
    _deficitController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    ref.listenManual(userIdentityProvider.select((identity) => identity.userId),
        (previous, next) {
      if (previous == next || !mounted) return;
      _saving = false;
      _syncingHealth = false;
      _load();
    });
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final owner = ref.read(userIdentityProvider).userId;
    setState(() {
      _loading = true;
      _loadError = false;
      _calorieController.clear();
      _deficitController.clear();
      _targetMode = IntakeTargetMode.expenditureMinusDeficit;
      _savedDeficit = 300;
      _activityFactor = 1.3;
      _birthYearController.clear();
      _wController.clear();
      _mController.clear();
    });
    try {
      final repo = ref.read(bodyProfileRepositoryProvider);
      final p = await repo.getProfile();
      if (!_current(generation, owner)) return;
      if (p != null) {
        setState(() {
          _wController.text = p['weight']?.toString() ?? '';
          _mController.text = p['muscle_mass']?.toString() ?? '';
        });
      }
      final up = await ref.read(userProfileRepositoryProvider).getProfile();
      if (!_current(generation, owner)) return;
      if (up?.birthYear != null && mounted) {
        setState(() {
          _birthYearController.text = up!.birthYear!.toString();
        });
      }
      final settings = await ref
          .read(nutritionRepositoryProvider)
          .getEnergyBudgetSettings(owner);
      if (_current(generation, owner)) {
        setState(() {
          _targetMode = settings.mode;
          _calorieController.text = settings.fixedTargetKcal?.toString() ?? '';
          _savedDeficit = settings.deficitKcal;
          _deficitController.text = '$_savedDeficit';
          _activityFactor = settings.baselineActivityFactor;
        });
      }
    } catch (_) {
      if (_current(generation, owner)) setState(() => _loadError = true);
    } finally {
      if (_current(generation, owner)) setState(() => _loading = false);
    }
  }

  Future<void> _saveProfile() async {
    if (_saving || _loading || _loadError) return;
    final rawTarget = _calorieController.text.trim();
    final target = int.tryParse(rawTarget);
    final deficit = int.tryParse(_deficitController.text.trim());
    final validDeficit = deficit != null && deficit >= 0 && deficit <= 1000;
    final generation = _generation;
    final owner = ref.read(userIdentityProvider).userId;
    final birthYearText = _birthYearController.text.trim();
    if (rawTarget.isNotEmpty && (target == null || target <= 0)) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('하루 섭취 목표를 양의 정수로 입력하세요.')));
      return;
    }
    if (_targetMode == IntakeTargetMode.expenditureMinusDeficit &&
        !validDeficit) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('칼로리 적자를 0~1000 사이 정수로 입력하세요.')));
      return;
    }
    final settings = EnergyBudgetSettings(
      mode: _targetMode,
      fixedTargetKcal: target,
      deficitKcal: validDeficit ? deficit : _savedDeficit,
      baselineActivityFactor: _activityFactor,
    );
    final today = nutritionDateKey(ref.read(diaryClockProvider)());
    final revision = ref.read(nutritionRevisionProvider.notifier);
    var profileSaved = false;
    setState(() => _saving = true);
    try {
      await ref.read(bodyCompositionRepositoryProvider).saveBodyProfile(
            owner,
            today,
            weightKg: double.tryParse(_wController.text) ?? 0,
            muscleKg: double.tryParse(_mController.text) ?? 0,
          );
      profileSaved = true;
      if (!_current(generation, owner)) return;
      final upRepo = ref.read(userProfileRepositoryProvider);
      final existing = await upRepo.getProfile();
      if (!_current(generation, owner)) return;
      if (existing != null) {
        final raw = birthYearText;
        final year = int.tryParse(raw);
        if (raw.isEmpty) {
          await upRepo.saveProfile(existing.copyWith(clearBirthYear: true));
        } else if (year != null) {
          await upRepo.saveProfile(existing.copyWith(birthYear: year));
        }
      }
      if (!_current(generation, owner)) return;
      await ref
          .read(nutritionRepositoryProvider)
          .setEnergyBudgetSettings(owner, settings);
      if (!_current(generation, owner)) return;
      _savedDeficit = settings.deficitKcal;
      ref.invalidate(onboardingProfileProvider);
      if (mounted && _current(generation, owner)) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('정보가 저장되었습니다.')));
      }
    } catch (_) {
      if (mounted && _current(generation, owner)) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('정보를 저장하지 못했습니다. 다시 시도하세요.')));
      }
    } finally {
      if (profileSaved) revision.state++;
      if (_current(generation, owner)) setState(() => _saving = false);
    }
  }

  Future<void> _syncHealthCardio() async {
    if (_syncingHealth) return;
    final generation = _generation;
    final owner = ref.read(userIdentityProvider).userId;
    final messenger = ScaffoldMessenger.of(context);
    final revision = ref.read(nutritionRevisionProvider.notifier);
    setState(() => _syncingHealth = true);
    try {
      requestWorkoutSync(ref.read(workoutRemoteSyncProvider), owner);
      final svc = ref.read(healthCardioSyncRepositoryProvider);
      final result = await svc.syncCardioFromHealth(
          userId: owner, requestPermissions: true);
      if (result.success) revision.state++;
      if (!_current(generation, owner)) return;
      if (result.success) {
        ref.read(sessionReviewRevisionProvider.notifier).state++;
      }
      final msg = result.success
          ? '유산소 ${result.sessionsImported}건을 가져왔습니다.'
          : (result.message ?? '동기화할 수 없습니다.');
      messenger.showSnackBar(SnackBar(content: Text(msg)));
    } finally {
      if (_current(generation, owner)) setState(() => _syncingHealth = false);
    }
  }

  Future<void> _openWorkoutSettings() async {
    final generation = _generation;
    final owner = ref.read(userIdentityProvider).userId;
    try {
      final profile =
          await ref.read(userProfileRepositoryProvider).getProfile();
      if (!mounted || !_current(generation, owner)) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (pageContext) => OnboardingScreen(
          initialProfile: profile,
          onComplete: () => Navigator.of(pageContext).pop(),
        ),
      ));
    } catch (_) {
      if (!mounted || !_current(generation, owner)) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('운동 설정을 불러오지 못했습니다. 다시 시도해 주세요.')));
    }
  }

  Widget _link(String label, IconData icon, VoidCallback onTap,
          {String? subtitle}) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon),
        title: Text(label),
        subtitle: subtitle == null ? null : Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      );

  Widget _budgetFields(bool enabled) {
    const activityFactors = [
      (1.2, '거의 앉아서'),
      (1.3, '가벼움'),
      (1.4, '보통'),
      (1.5, '활동적'),
    ];
    final expenditureMode =
        _targetMode == IntakeTargetMode.expenditureMinusDeficit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final mode in IntakeTargetMode.values)
              ChoiceChip(
                label: Text(mode.label),
                selected: mode == _targetMode,
                onSelected:
                    enabled ? (_) => setState(() => _targetMode = mode) : null,
              ),
          ],
        ),
        const SizedBox(height: AppCard.contentGap),
        TextField(
          key: const Key('profile-calorie-target'),
          controller: _calorieController,
          enabled: enabled,
          decoration: InputDecoration(
            labelText: '고정 목표 (kcal)',
            helperText: expenditureMode ? '기초대사량 정보가 없을 때 사용' : '선택 입력',
          ),
          keyboardType: TextInputType.number,
        ),
        if (expenditureMode) ...[
          const SizedBox(height: AppCard.contentGap),
          TextField(
            controller: _deficitController,
            enabled: enabled,
            decoration: const InputDecoration(
              labelText: '칼로리 적자 (kcal)',
              helperText: '0~1000 kcal',
            ),
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 8),
          const Text('섭취 한도 = 총 소모(기초+활동) − 적자'),
        ],
        const SizedBox(height: AppCard.contentGap),
        const Text('생활 활동 계수'),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final (factor, label) in activityFactors)
              ChoiceChip(
                label: Text('$factor $label'),
                selected: factor == _activityFactor,
                onSelected: enabled
                    ? (_) => setState(() => _activityFactor = factor)
                    : null,
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final onboarding = ref.watch(onboardingProfileProvider);
    final activityView = ref.watch(weeklyActivityViewProvider);
    final enabled = !_loading && !_saving && !_loadError;
    return Scaffold(
      appBar: AppBar(title: const Text('프로필')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_loading) const LinearProgressIndicator(),
          if (_loadError)
            TextButton(
                onPressed: _load, child: const Text('프로필을 불러오지 못했습니다. 다시 시도')),
          AppCard(
            title: '운동 설정',
            footer: OutlinedButton(
              onPressed: _openWorkoutSettings,
              child: const Text('운동 설정 확인'),
            ),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(onboarding.asData?.value?.goal.label ?? '설정 확인 필요'),
              const SizedBox(height: AppCard.contentGap),
              const Divider(),
              _link('유산소 시간 표시 방식', Icons.tune_rounded,
                  () => openWeeklyActivitySettings(context),
                  subtitle: activityView.asData?.value.label),
            ]),
          ),
          const SizedBox(height: AppTheme.cardGap),
          AppCard(
            title: '신체 정보',
            child: Column(children: [
              TextField(
                controller: _wController,
                enabled: enabled,
                decoration: const InputDecoration(labelText: '몸무게 (kg)'),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
              ),
              const SizedBox(height: AppCard.contentGap),
              TextField(
                controller: _mController,
                enabled: enabled,
                decoration: const InputDecoration(labelText: '골격근량 (kg)'),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
              ),
              const SizedBox(height: AppCard.contentGap),
              TextField(
                controller: _birthYearController,
                enabled: enabled,
                decoration: const InputDecoration(
                  labelText: '출생연도 (선택)',
                  hintText: '예: 1990',
                  helperText: '심박 존 참고용',
                ),
                keyboardType: TextInputType.number,
              ),
            ]),
          ),
          const SizedBox(height: AppTheme.cardGap),
          AppCard(
            title: '하루 섭취 목표',
            footer: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: enabled ? _saveProfile : null,
                child: Text(_saving ? '저장 중' : '저장하기'),
              ),
            ),
            child: _budgetFields(enabled),
          ),
          const SizedBox(height: AppTheme.cardGap),
          AppCard(
            title: '기록',
            child: Column(children: [
              _link(
                  '상세 운동 기록',
                  Icons.history,
                  () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => const WorkoutHistoryListScreen()))),
              const Divider(),
              _link(
                  '시즌 3대 기록',
                  Icons.timeline_outlined,
                  () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => const Big3CompetitionScreen()))),
            ]),
          ),
          const SizedBox(height: AppTheme.cardGap),
          AppCard(
            title: '연결과 공유',
            child: Column(children: [
              _link(
                  '운동 일정 가져오기',
                  Icons.event_available_outlined,
                  () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => const CalendarImportScreen())),
                  subtitle: '삼성·구글 캘린더'),
              const Divider(),
              _link(
                  '상세 현황 공유',
                  Icons.share_outlined,
                  () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => const ActivityExportScreen()))),
              const Divider(),
              _link('유산소 동기화', Icons.favorite_outline, _syncHealthCardio,
                  subtitle: 'Health Connect · Apple 건강'),
            ]),
          ),
        ],
      ),
    );
  }
}
