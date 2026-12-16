import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/providers/repository_providers.dart';

enum WeeklyActivityView {
  summary('이번 주 요약'),
  trend('지표별 추이'),
  table('주별 비교표');

  const WeeklyActivityView(this.label);
  final String label;
}

final activityPreferencesProvider = Provider((_) => SharedPreferencesAsync());

final weeklyActivityViewProvider =
    AsyncNotifierProvider<WeeklyActivityPreference, WeeklyActivityView>(
        WeeklyActivityPreference.new);

class WeeklyActivityPreference extends AsyncNotifier<WeeklyActivityView> {
  String _key(String owner) => 'weekly_activity_view.v1.$owner';

  @override
  Future<WeeklyActivityView> build() async {
    final owner = ref.watch(userIdentityProvider).userId;
    final saved =
        await ref.watch(activityPreferencesProvider).getString(_key(owner));
    return WeeklyActivityView.values.asNameMap()[saved] ??
        WeeklyActivityView.summary;
  }

  Future<void> save(WeeklyActivityView view) async {
    final owner = ref.read(userIdentityProvider).userId;
    await ref
        .read(activityPreferencesProvider)
        .setString(_key(owner), view.name);
    if (ref.read(userIdentityProvider).userId == owner) state = AsyncData(view);
  }
}
