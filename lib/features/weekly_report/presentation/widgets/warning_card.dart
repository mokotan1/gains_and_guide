import 'package:flutter/material.dart';
import '../../domain/models/report_section.dart';

class WarningCard extends StatelessWidget {
  final List<WarningInsight> warnings;
  const WarningCard({super.key, required this.warnings});
  @override
  Widget build(BuildContext context) => Column(children: [
        for (final item in warnings)
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('강도와 기록 비중',
                        style: Theme.of(context).textTheme.bodySmall),
                    const SizedBox(height: 8),
                    Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.info_outline_rounded,
                              size: 22,
                              color: Theme.of(context).colorScheme.tertiary),
                          const SizedBox(width: 8),
                          Expanded(
                              child: Text(item.title,
                                  style:
                                      Theme.of(context).textTheme.titleMedium)),
                        ]),
                    const SizedBox(height: 8),
                    Text(item.description),
                  ],
                )),
          ),
      ]);
}
