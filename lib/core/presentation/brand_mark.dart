import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: AppTheme.navy,
          borderRadius: BorderRadius.circular(size * 0.28),
        ),
        child: Image.asset(
          'assets/brand/mark.png',
          width: size,
          height: size,
          filterQuality: FilterQuality.medium,
          excludeFromSemantics: true,
        ),
      );
}

/// Keeps the app name accessible even when only the symbol fits.
class BrandHeader extends StatelessWidget {
  const BrandHeader({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 28.0 : 36.0;
    final fontSize = compact ? 16.0 : 22.0;
    return Semantics(
      label: 'Gains & Guide',
      excludeSemantics: true,
      child: LayoutBuilder(builder: (context, bounds) {
        final scaled = MediaQuery.textScalerOf(context).scale(fontSize);
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            BrandMark(size: size),
            if (bounds.maxWidth >= size + 8 + scaled * 7.5) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Gains & Guide',
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: fontSize,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
              ),
            ],
          ],
        );
      }),
    );
  }
}
