import 'package:flutter/material.dart';

import '../../../utils/date_range.dart';

/// Muted line showing the window [preset] actually filters by, e.g.
/// `Dec 1 – Dec 12`. Renders nothing (no gap) for "all time".
class EffectiveRangeText extends StatelessWidget {
  const EffectiveRangeText(this.preset, {super.key});

  final DateRangePreset preset;

  @override
  Widget build(BuildContext context) {
    final label = formatDateRange(resolveDateRange(preset));
    if (label == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        label,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
