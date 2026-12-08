import 'package:flutter/material.dart';
import '../../domain/models/report_section.dart';

class PerformanceCard extends StatelessWidget {
  final List<PerformanceInsight> insights;
  const PerformanceCard({super.key, required this.insights});
  @override
  Widget build(BuildContext context) => Column(children: [
        for (final item in insights)
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('수행 변화', style: Theme.of(context).textTheme.bodySmall),
                    const SizedBox(height: 8),
                    Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.trending_up_rounded,
                              size: 22,
                              color: Theme.of(context).colorScheme.primary),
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
