import 'package:flutter/material.dart';

import '../data/records_oauth.dart';

/// Same 24-unit paths as the provider marks in the web profile.
class SocialMark extends CustomPainter {
  const SocialMark(this.provider);
  final RecordsProvider provider;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final fill = Paint();
    switch (provider) {
      case RecordsProvider.google:
        canvas.drawPath(
          Path()
            ..moveTo(22.56, 12.25)
            ..relativeCubicTo(0, -.78, -.07, -1.53, -.2, -2.25)
            ..lineTo(12, 10)
            ..lineTo(12, 14.26)
            ..lineTo(17.92, 14.26)
            ..relativeCubicTo(-.26, 1.37, -1.04, 2.53, -2.21, 3.31)
            ..lineTo(15.71, 20.33)
            ..lineTo(19.28, 20.33)
            ..relativeCubicTo(2.08, -1.92, 3.28, -4.74, 3.28, -8.08)
            ..close(),
          fill..color = const Color(0xff4285f4),
        );
        canvas.drawPath(
          Path()
            ..moveTo(12, 23)
            ..relativeCubicTo(2.97, 0, 5.46, -.98, 7.28, -2.67)
            ..lineTo(15.71, 17.57)
            ..relativeCubicTo(-.98, .66, -2.23, 1.06, -3.71, 1.06)
            ..relativeCubicTo(-2.86, 0, -5.29, -1.93, -6.16, -4.53)
            ..lineTo(2.18, 14.1)
            ..lineTo(2.18, 16.94)
            ..arcToPoint(const Offset(12, 23),
                radius: const Radius.circular(11), clockwise: false)
            ..close(),
          fill..color = const Color(0xff34a853),
        );
        canvas.drawPath(
          Path()
            ..moveTo(5.84, 14.09)
            ..arcToPoint(const Offset(5.84, 9.91),
                radius: const Radius.circular(6.6))
            ..lineTo(5.84, 7.07)
            ..lineTo(2.18, 7.07)
            ..arcToPoint(const Offset(2.18, 16.93),
                radius: const Radius.circular(11), clockwise: false)
            ..close(),
          fill..color = const Color(0xfffbbc05),
        );
        canvas.drawPath(
          Path()
            ..moveTo(12, 5.38)
            ..relativeCubicTo(1.62, 0, 3.06, .56, 4.2, 1.64)
            ..lineTo(19.35, 3.87)
            ..arcToPoint(const Offset(12, 1),
                radius: const Radius.circular(10.55), clockwise: false)
            ..arcToPoint(const Offset(2.18, 7.07),
                radius: const Radius.circular(11), clockwise: false)
            ..lineTo(5.84, 9.91)
            ..cubicTo(6.71, 7.31, 9.14, 5.38, 12, 5.38)
            ..close(),
          fill..color = const Color(0xffea4335),
        );
      case RecordsProvider.kakao:
        canvas.drawPath(
          Path()
            ..moveTo(12, 2)
            ..cubicTo(5.92, 2, 1, 5.85, 1, 10.6)
            ..relativeCubicTo(0, 3.04, 2.02, 5.7, 5.06, 7.24)
            ..lineTo(4.98, 21.81)
            ..relativeCubicTo(-.11, .4, .23, .56, .5, .38)
            ..lineTo(10.21, 19.09)
            ..relativeCubicTo(.58, .08, 1.18, .12, 1.79, .12)
            ..relativeCubicTo(6.08, 0, 11, -3.85, 11, -8.61)
            ..cubicTo(23, 5.84, 18.08, 2, 12, 2)
            ..close(),
          fill..color = Colors.black,
        );
      case RecordsProvider.naver:
        canvas.drawPath(
          Path()
            ..moveTo(2, 2)
            ..lineTo(8.5, 2)
            ..lineTo(15.5, 12)
            ..lineTo(15.5, 2)
            ..lineTo(22, 2)
            ..lineTo(22, 22)
            ..lineTo(15.5, 22)
            ..lineTo(8.5, 12)
            ..lineTo(8.5, 22)
            ..lineTo(2, 22)
            ..close(),
          fill..color = Colors.white,
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(SocialMark oldDelegate) =>
      oldDelegate.provider != provider;
}
