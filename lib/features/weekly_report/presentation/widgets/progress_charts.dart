import '../../../../core/presentation/app_card.dart';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

String progressNumber(num value) =>
    NumberFormat('#,##0.##', 'ko_KR').format(value);
String progressSigned(num value) =>
    '${value > 0 ? '+' : ''}${progressNumber(value)}';
String progressDay(String date) =>
    DateFormat('M/d').format(DateTime.parse(date));

class ProgressPanel extends StatelessWidget {
  const ProgressPanel(this.title, this.children, {super.key});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => AppCard(
        margin: const EdgeInsets.only(bottom: 12),
        title: title,
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );
}
