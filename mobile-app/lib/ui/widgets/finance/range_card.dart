import 'package:flutter/material.dart';

import '../../../utils/date_range.dart';
import 'date_range_selector.dart';

/// A card with a bold title and its own date range pill in the header, then
/// [children] stretched below.
class RangeCard extends StatelessWidget {
  const RangeCard({
    required this.title,
    required this.preset,
    required this.onSelected,
    required this.children,
    super.key,
  });

  final String title;
  final DateRangePreset preset;
  final ValueChanged<DateRangePreset> onSelected;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                DateRangeSelector(value: preset, onSelected: onSelected),
              ],
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}
