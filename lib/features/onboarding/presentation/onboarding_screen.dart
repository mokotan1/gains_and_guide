import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/domain/models/user_profile.dart';
import '../../../core/providers/repository_providers.dart';
import '../domain/onboarding_state.dart';
import 'providers/onboarding_providers.dart';
import 'widgets/equipment_selection_page.dart';
import 'widgets/experience_selection_page.dart';
import 'widgets/frequency_selection_page.dart';
import 'widgets/goal_selection_page.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  final VoidCallback onComplete;
  final UserProfile? initialProfile;

  const OnboardingScreen(
      {super.key, required this.onComplete, this.initialProfile});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  late final PageController _pageController;
  bool _saving = false;

  static const _pages = [
    GoalSelectionPage(),
    ExperienceSelectionPage(),
    FrequencySelectionPage(),
    EquipmentSelectionPage(),
  ];

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    if (widget.initialProfile != null) {
      Future.microtask(() {
        if (mounted) {
          ref
              .read(onboardingStateProvider.notifier)
              .loadProfile(widget.initialProfile!);
        }
      });
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _onNext() async {
    final notifier = ref.read(onboardingStateProvider.notifier);
    final state = ref.read(onboardingStateProvider);

    if (state.currentPage < OnboardingState.totalPages - 1) {
      notifier.nextPage();
      await _pageController.nextPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    } else if (state.isComplete) {
      await _completeOnboarding();
    }
  }

  Future<void> _onPrevious() async {
    final notifier = ref.read(onboardingStateProvider.notifier);
    notifier.previousPage();
    await _pageController.previousPage(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  Future<void> _completeOnboarding() async {
    if (_saving) return;
    setState(() => _saving = true);
    final notifier = ref.read(onboardingStateProvider.notifier);
    final service = ref.read(onboardingServiceProvider);

    try {
      final updated = notifier.buildProfile();
      final original = widget.initialProfile;
      final profile = original == null
          ? updated
          : original.copyWith(
              goal: updated.goal,
              level: updated.level,
              frequency: updated.frequency,
              equipment: updated.equipment,
            );
      await service.completeOnboarding(profile);
      ref.invalidate(onboardingProfileProvider);
      if (mounted) {
        widget.onComplete();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('설문 저장에 실패했습니다: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(onboardingStateProvider);

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(state),
            Expanded(
              child: PageView(
                controller: _pageController,
                physics: const NeverScrollableScrollPhysics(),
                children: _pages,
              ),
            ),
            _buildBottomBar(state),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(OnboardingState state) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Gains & Guide',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.primaryBlue,
                  letterSpacing: -0.3,
                ),
              ),
              Text(
                '${state.currentPage + 1} / ${OnboardingState.totalPages}',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.black45,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(children: [
            for (var page = 0; page < OnboardingState.totalPages; page++)
              Expanded(
                child: Container(
                  height: 5,
                  margin: EdgeInsets.only(
                      right: page == OnboardingState.totalPages - 1 ? 0 : 5),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    color: page <= state.currentPage
                        ? AppTheme.primary
                        : AppTheme.line,
                  ),
                ),
              ),
          ]),
        ],
      ),
    );
  }

  Widget _buildBottomBar(OnboardingState state) {
    final isFirstPage = state.currentPage == 0;
    final isLastPage = state.currentPage == OnboardingState.totalPages - 1;

    return Container(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppTheme.line)),
      ),
      child: Row(
        children: [
          if (!isFirstPage)
            Expanded(
              child: OutlinedButton(
                onPressed: _saving ? null : _onPrevious,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  side: const BorderSide(color: Color(0xFFD1D5DB)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  '이전',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Colors.black54,
                  ),
                ),
              ),
            ),
          if (!isFirstPage) const SizedBox(width: 12),
          Expanded(
            flex: isFirstPage ? 1 : 1,
            child: FilledButton(
              onPressed: state.canProceed && !_saving ? _onNext : null,
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primaryBlue,
                disabledBackgroundColor: const Color(0xFFD1D5DB),
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                _saving
                    ? '저장 중'
                    : isLastPage
                        ? (widget.initialProfile == null ? '시작하기' : '설정 저장')
                        : '다음',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
