import 'package:flutter/material.dart';

import '../../../theme/catppuccin_theme.dart';
import '../../../utils/currency_format.dart';
import '../../../utils/time_format.dart';

/// The label above each local day's rows, with that day's net (income minus
/// expense) on the right when there is one. The net is a quiet arrow plus the
/// absolute amount: no sign, no colour on the number.
class DayHeader extends StatelessWidget {
  const DayHeader({
    required this.day,
    required this.net,
    required this.currency,
    super.key,
  });

  final DateTime day;
  // Decimal string; negative means a net-spend day. Null hides the net.
  final String? net;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final outline = theme.colorScheme.outline;
    final value = double.tryParse(net ?? '');
    final spent = value != null && value < 0;
    final amount = value == null ? '' : formatNumber(value.abs());
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 16, 8, 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              dayHeaderLabel(day),
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (value != null)
            Semantics(
              label: 'Net ${spent ? 'spent' : 'earned'} $amount $currency',
              excludeSemantics: true,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    spent ? Icons.south_east : Icons.north_east,
                    size: 13,
                    color: (spent ? AppTheme.expense : AppTheme.income)
                        .withValues(alpha: 0.6),
                  ),
                  const SizedBox(width: 3),
                  Text.rich(
                    TextSpan(
                      text: amount,
                      children: [
                        TextSpan(
                          text: ' $currency',
                          style: const TextStyle(fontSize: 10),
                        ),
                      ],
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: outline,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
