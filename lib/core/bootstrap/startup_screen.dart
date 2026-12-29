import 'package:flutter/material.dart';
import 'package:gains_and_guide/core/presentation/brand_mark.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';

/// 앱 부팅 중 진행 상태를 표시하는 시작 화면.
class StartupScreen extends StatelessWidget {
  const StartupScreen({
    super.key,
    required this.message,
    required this.progress,
  });

  final String message;

  /// 0.0 ~ 1.0
  final double progress;

  @override
  Widget build(BuildContext context) {
    final clampedProgress = progress.clamp(0.0, 1.0);
    return _BrandSplash(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 200,
            child: LinearProgressIndicator(
              value: clampedProgress > 0 ? clampedProgress : null,
              minHeight: 4,
              backgroundColor: Colors.white24,
              color: AppTheme.accent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: Colors.white70,
            ),
          ),
        ],
      ),
    );
  }
}

/// 온보딩 완료 여부 확인 등 짧은 로딩 구간용 간단 스플래시.
class AppLoadingSplash extends StatelessWidget {
  const AppLoadingSplash({super.key});

  @override
  Widget build(BuildContext context) {
    return const _BrandSplash(
      child: SizedBox.square(
        dimension: 24,
        child: CircularProgressIndicator(
          strokeWidth: 2.5,
          color: AppTheme.accent,
        ),
      ),
    );
  }
}

class _BrandSplash extends StatelessWidget {
  const _BrandSplash({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.navy,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const BrandMark(size: 144),
                const Text(
                  'Gains & Guide',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 32),
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Center(heightFactor: 1, child: child),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
