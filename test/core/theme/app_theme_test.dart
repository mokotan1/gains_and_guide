import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

void main() {
  for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
    final colors = theme.colorScheme;
    test('${theme.brightness} actions, labels and status chips stay readable',
        () {
      for (final (foreground, background) in [
        (colors.primary, colors.surface),
        (colors.onPrimary, colors.primary),
        (colors.onSurface, theme.scaffoldBackgroundColor),
        (colors.onSurfaceVariant, colors.surfaceContainer),
        (colors.onPrimaryContainer, colors.primaryContainer),
        (colors.onSecondaryContainer, colors.secondaryContainer),
        (colors.onTertiaryContainer, colors.tertiaryContainer),
        (colors.onErrorContainer, colors.errorContainer),
        (colors.onError, colors.error),
        (AppTheme.navy, AppTheme.accent),
        (AppTheme.onNavyMuted, AppTheme.navyRaised),
      ]) {
        expect(contrast(foreground, background), greaterThanOrEqualTo(4.5),
            reason: '$foreground on $background');
      }
    });

    test('${theme.brightness} chart series remain distinct from the surface',
        () {
      final series = [...colors.comparisonSeries, colors.gold];
      expect(series.toSet(), hasLength(4));
      for (final color in series) {
        expect(contrast(color, colors.surface), greaterThanOrEqualTo(3));
      }
    });
  }
}
