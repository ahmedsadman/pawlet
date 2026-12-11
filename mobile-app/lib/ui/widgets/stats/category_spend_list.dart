import 'package:flutter/material.dart';

import '../../../models/finance/category_spend.dart';
import '../../../utils/currency_format.dart';

/// Category rows (dot, name, share, amount, share bar) for the Stats tab.
/// Expects [data] already sorted by amount, highest first.
class CategorySpendList extends StatelessWidget {
  const CategorySpendList({
    required this.data,
    required this.selectedId,
    required this.onSelect,
    this.currency = '',
    super.key,
  });

  final List<CategorySpend> data;
  final int? selectedId;
  final ValueChanged<int?> onSelect;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final total = data.fold(0.0, (s, c) => s + c.amount.toDouble());
    return Column(
      children: [
        for (final c in data)
          _Row(
            spend: c,
            share: total > 0 ? c.amount.toDouble() / total : 0,
            currency: currency,
            selected: c.categoryId == selectedId,
            dimmed: selectedId != null && c.categoryId != selectedId,
            onTap: () =>
                onSelect(c.categoryId == selectedId ? null : c.categoryId),
          ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.spend,
    required this.share,
    required this.currency,
    required this.selected,
    required this.dimmed,
    required this.onTap,
  });

  final CategorySpend spend;
  final double share;
  final String currency;
  final bool selected;
  final bool dimmed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = Color(spend.argb);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Opacity(
        opacity: dimmed ? 0.5 : 1,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      spend.name,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: selected ? FontWeight.bold : null,
                      ),
                    ),
                  ),
                  Text(
                    '${(share * 100).round()}%',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    formatMoney(spend.amount.toDouble(), currency),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: share,
                  minHeight: 3,
                  color: color,
                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
