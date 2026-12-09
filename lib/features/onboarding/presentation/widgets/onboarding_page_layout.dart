import 'package:flutter/material.dart';

class OnboardingPageLayout extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<Widget> children;
  final Widget? bottomHint;

  const OnboardingPageLayout({
    super.key,
    required this.title,
    required this.subtitle,
    required this.children,
    this.bottomHint,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          ...children,
          if (bottomHint != null) ...[
            const SizedBox(height: 8),
            bottomHint!,
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}
