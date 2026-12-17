import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gains_and_guide/core/bootstrap/app_initializer.dart';
import 'package:gains_and_guide/core/bootstrap/startup_screen.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/features/home/presentation/body_profile_screen.dart';
import 'package:gains_and_guide/features/home/presentation/home_screen.dart';
import 'package:gains_and_guide/features/home/presentation/today_screen.dart';
import 'package:gains_and_guide/features/onboarding/presentation/onboarding_screen.dart';
import 'package:gains_and_guide/features/onboarding/presentation/providers/onboarding_providers.dart';
import 'features/calendar/presentation/calendar_screen.dart';
import 'core/workout_provider.dart';
import 'features/nutrition/presentation/nutrition_screen.dart';
import 'features/nutrition/application/nutrition_providers.dart';
import 'features/product_preview/presentation/android_product_preview.dart';
import 'features/routine/presentation/program_selection_screen.dart';
import 'features/weekly_report/presentation/workout_progress_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (androidProductPreviewEnabled) {
    runApp(const AndroidProductPreview());
    return;
  }
  runApp(const ProviderScope(child: MyApp()));
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Gains & Guide',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.light,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      home: const AppInitializer(app: AppEntryPoint()),
    );
  }
}

class AppEntryPoint extends ConsumerStatefulWidget {
  const AppEntryPoint({super.key});

  @override
  ConsumerState<AppEntryPoint> createState() => _AppEntryPointState();
}

class _AppEntryPointState extends ConsumerState<AppEntryPoint> {
  bool _onboardingJustCompleted = false;

  void _handleOnboardingComplete() {
    setState(() => _onboardingJustCompleted = true);
  }

  @override
  Widget build(BuildContext context) {
    if (_onboardingJustCompleted) {
      return const MainScreen();
    }

    final asyncCompleted = ref.watch(onboardingCompletedProvider);

    return asyncCompleted.when(
      data: (completed) => completed
          ? const MainScreen()
          : OnboardingScreen(onComplete: _handleOnboardingComplete),
      loading: () => const AppLoadingSplash(),
      error: (_, __) => const MainScreen(),
    );
  }
}

class MainScreen extends ConsumerStatefulWidget {
  const MainScreen({super.key});

  @override
  ConsumerState<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends ConsumerState<MainScreen> {
  _MainTab _selected = _MainTab.today;
  final _visited = {_MainTab.today};
  int _reportEntry = 0;
  bool _showStepsFirst = false;

  void _openReport({DateTime? stepsDate}) {
    if (stepsDate != null) {
      ref.read(selectedDiaryDateProvider.notifier).state =
          DateUtils.dateOnly(stepsDate);
    }
    _showStepsFirst = stepsDate != null;
    _reportEntry++;
    _select(_MainTab.report);
  }

  void _select(_MainTab tab) {
    if (tab == _MainTab.today || tab == _MainTab.workout) {
      ref
          .read(workoutProvider.notifier)
          .refreshForCurrentDate()
          .catchError((Object _) {});
    }
    if (tab == _MainTab.today ||
        tab == _MainTab.nutrition ||
        tab == _MainTab.report) {
      ref.read(nutritionRevisionProvider.notifier).state++;
    }
    setState(() {
      _selected = tab;
      _visited.add(tab);
    });
  }

  void _openCalendar() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (routeContext) => CalendarScreen(
        onOpenWorkout: () {
          Navigator.of(routeContext).pop();
          _select(_MainTab.workout);
        },
        onOpenNutrition: () {
          Navigator.of(routeContext).pop();
          _select(_MainTab.nutrition);
        },
      ),
    ));
  }

  Widget _screen(_MainTab tab) {
    if (!_visited.contains(tab)) return const SizedBox.shrink();
    return switch (tab) {
      _MainTab.today => TodayScreen(
          onWorkout: () => _select(_MainTab.workout),
          onPrograms: () => _select(_MainTab.programs),
          onReport: _openReport,
          onSteps: (date) => _openReport(stepsDate: date),
          onCalendar: _openCalendar,
          onProfile: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const BodyProfileScreen()),
          ),
        ),
      _MainTab.workout => const HomeScreen(),
      _MainTab.report => WorkoutProgressScreen(
          key: ValueKey((DateUtils.dateOnly(DateTime.now()), _reportEntry)),
          openSteps: _showStepsFirst),
      _MainTab.programs => const ProgramSelectionScreen(),
      _MainTab.nutrition => const NutritionScreen(),
    };
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(workoutCardioRestSyncProvider);
    return Scaffold(
      body: IndexedStack(
        index: _selected.index,
        children: _MainTab.values.map(_screen).toList(),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selected.index,
        onDestinationSelected: (index) => _select(_MainTab.values[index]),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), label: '오늘'),
          NavigationDestination(icon: Icon(Icons.fitness_center), label: '운동'),
          NavigationDestination(icon: Icon(Icons.show_chart), label: '리포트'),
          NavigationDestination(
              icon: Icon(Icons.event_note_outlined), label: '프로그램'),
          NavigationDestination(
              icon: Icon(Icons.restaurant_outlined), label: '식단'),
        ],
      ),
    );
  }
}

enum _MainTab { today, workout, report, programs, nutrition }
