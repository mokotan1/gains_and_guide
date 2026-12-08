import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gains_and_guide/core/bootstrap/app_initializer.dart';
import 'package:gains_and_guide/core/bootstrap/startup_screen.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/features/home/presentation/body_profile_screen.dart';
import 'package:gains_and_guide/features/home/presentation/home_screen.dart';
import 'package:gains_and_guide/features/onboarding/presentation/onboarding_screen.dart';
import 'package:gains_and_guide/features/onboarding/presentation/providers/onboarding_providers.dart';
import 'features/calendar/presentation/calendar_screen.dart';
import 'core/workout_provider.dart';
import 'features/nutrition/presentation/nutrition_screen.dart';
import 'features/nutrition/application/nutrition_providers.dart';
import 'features/product_preview/presentation/android_product_preview.dart';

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
  int _selectedIndex = 0;

  late final List<Widget> _screens;

  @override
  void initState() {
    super.initState();
    _screens = [
      const HomeScreen(),
      CalendarScreen(
          onOpenWorkout: () => _select(0), onOpenNutrition: () => _select(2)),
      const NutritionScreen(),
      const BodyProfileScreen(),
    ];
  }

  void _select(int index) {
    if (index == 0) {
      ref
          .read(workoutProvider.notifier)
          .refreshForCurrentDate()
          .catchError((Object _) {});
    }
    if (index == 1 || index == 2) {
      ref.read(nutritionRevisionProvider.notifier).state++;
    }
    setState(() => _selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: _screens,
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        left: false,
        right: false,
        child: BottomNavigationBar(
          currentIndex: _selectedIndex,
          onTap: _select,
          backgroundColor: Colors.white,
          selectedItemColor: AppTheme.primaryBlue,
          unselectedItemColor: const Color(0xFF536174),
          selectedFontSize: 14,
          unselectedFontSize: 14,
          type: BottomNavigationBarType.fixed,
          items: const [
            BottomNavigationBarItem(
                icon: Icon(Icons.fitness_center), label: '내 운동'),
            BottomNavigationBarItem(
                icon: Icon(Icons.calendar_month), label: '캘린더'),
            BottomNavigationBarItem(
                icon: Icon(Icons.restaurant_outlined), label: '식단'),
            BottomNavigationBarItem(icon: Icon(Icons.person), label: '프로필'),
          ],
        ),
      ),
    );
  }
}
