import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/domain/models/user_profile.dart';
import '../providers/onboarding_providers.dart';
import 'selection_hint_banner.dart';
import 'onboarding_page_layout.dart';
import 'selection_card.dart';

class EquipmentSelectionPage extends ConsumerWidget {
  const EquipmentSelectionPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedSet = ref.watch(
      onboardingStateProvider.select((s) => s.equipment),
    );
    final notifier = ref.read(onboardingStateProvider.notifier);

    return OnboardingPageLayout(
      title: '주로 어떤 장비를 사용하여\n운동하시나요?',
      subtitle: '복수 선택이 가능합니다. 운동 카탈로그를 환경에 맞게 필터링합니다.',
      bottomHint: const SelectionHintBanner(
        text: '주로 사용하는 장비를 운동 설정에 저장합니다. 운동 사이클은 루틴 설정에서 선택할 수 있습니다.',
      ),
      children: [
        for (final equip in EquipmentType.values) ...[
          SelectionCard(
            multiple: true,
            title: equip.label,
            subtitle: equip.description,
            isSelected: selectedSet.contains(equip),
            onTap: () => notifier.toggleEquipment(equip),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}
