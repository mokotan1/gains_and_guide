import 'package:flutter/material.dart';

/// Shared card geometry for the workout, calendar, food and profile screens.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.title,
    this.trailing,
    this.footer,
    this.margin = EdgeInsets.zero,
  });

  static const padding = 16.0;
  static const headerGap = 16.0;
  static const contentGap = 12.0;
  static const footerGap = 16.0;

  final String? title;
  final Widget? trailing;
  final Widget child;
  final Widget? footer;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) => Card(
        margin: margin,
        child: Padding(
          padding: const EdgeInsets.all(padding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null || trailing != null) ...[
                LayoutBuilder(builder: (context, constraints) {
                  final heading = Text(title ?? '',
                      style: Theme.of(context).textTheme.titleMedium);
                  if (trailing == null) return heading;
                  if (constraints.maxWidth < 230 ||
                      MediaQuery.textScalerOf(context).scale(1) > 1.3) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [heading, const SizedBox(height: 8), trailing!],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: heading),
                      const SizedBox(width: 12),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                            maxWidth: constraints.maxWidth * .45),
                        child: trailing!,
                      ),
                    ],
                  );
                }),
                const SizedBox(height: headerGap),
              ],
              child,
              if (footer != null) ...[
                const SizedBox(height: footerGap),
                const Divider(height: 1),
                const SizedBox(height: contentGap),
                footer!,
              ],
            ],
          ),
        ),
      );
}

enum AppStatusTone { neutral, success, warning, danger }

class AppStatusChip extends StatelessWidget {
  const AppStatusChip(this.label,
      {super.key, this.tone = AppStatusTone.neutral});
  final String label;
  final AppStatusTone tone;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (background, foreground) = switch (tone) {
      AppStatusTone.success => dark
          ? (const Color(0xFF203D32), const Color(0xFF8BDFB7))
          : (const Color(0xFFEAF6EE), const Color(0xFF176C48)),
      AppStatusTone.warning => dark
          ? (const Color(0xFF443622), const Color(0xFFF2C378))
          : (const Color(0xFFFFF3DC), const Color(0xFF854D00)),
      AppStatusTone.danger => dark
          ? (const Color(0xFF482C31), const Color(0xFFFFB1B1))
          : (const Color(0xFFFFEDEE), const Color(0xFFAD3030)),
      AppStatusTone.neutral => dark
          ? (const Color(0xFF2B3440), const Color(0xFFB9C3D0))
          : (const Color(0xFFF3F5F8), const Color(0xFF536174)),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
          color: background, borderRadius: BorderRadius.circular(7)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        child: Text(label,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: foreground, fontWeight: FontWeight.w600)),
      ),
    );
  }
}
