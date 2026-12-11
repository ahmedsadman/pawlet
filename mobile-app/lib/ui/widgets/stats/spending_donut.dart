import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../../models/finance/category_spend.dart';
import '../../../utils/currency_format.dart';

/// Thin-ring donut of spending per category, with the total (or the selected
/// slice's name, amount and share) in the middle. Selection is owned by the
/// caller; tapping the selected slice, or empty space, reports `null`.
class SpendingDonut extends StatelessWidget {
  const SpendingDonut({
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

  static const double _ring = 16;
  static const double _ringSelected = 24;
  static const double _size = 220;
  static const double _dimAlpha = 0.3;

  double get _total => data.fold(0.0, (s, c) => s + c.amount.toDouble());

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final empty = data.isEmpty || _total <= 0;
    final hasSelection = !empty && data.any((c) => c.categoryId == selectedId);

    final sections = empty
        ? [
            PieChartSectionData(
              value: 1,
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
              radius: _ring,
              showTitle: false,
            ),
          ]
        : [
            for (final c in data)
              PieChartSectionData(
                value: c.amount.toDouble(),
                color: _sliceColor(c, hasSelection),
                radius: c.categoryId == selectedId ? _ringSelected : _ring,
                showTitle: false,
                cornerRadius: 8,
              ),
          ];

    return SizedBox(
      height: _size,
      width: _size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          PieChart(
            PieChartData(
              sections: sections,
              centerSpaceRadius: _size / 2 - _ringSelected,
              sectionsSpace: empty ? 0 : 4,
              startDegreeOffset: -90,
              borderData: FlBorderData(show: false),
              pieTouchData: PieTouchData(
                enabled: !empty,
                touchCallback: (event, response) {
                  if (event is! FlTapUpEvent) return;
                  final i = response?.touchedSection?.touchedSectionIndex ?? -1;
                  if (i < 0 || i >= data.length) {
                    onSelect(null);
                    return;
                  }
                  final id = data[i].categoryId;
                  onSelect(id == selectedId ? null : id);
                },
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 40),
            child: _center(context, empty),
          ),
        ],
      ),
    );
  }

  Color _sliceColor(CategorySpend c, bool hasSelection) {
    final color = Color(c.argb);
    return hasSelection && c.categoryId != selectedId
        ? color.withValues(alpha: _dimAlpha)
        : color;
  }

  Widget _center(BuildContext context, bool empty) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    if (empty) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Nothing yet',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'No categorized expenses in this range',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      );
    }
    final selected = data.where((c) => c.categoryId == selectedId).firstOrNull;
    if (selected == null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              formatMoney(_total, currency),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          Text(
            'categorized spending',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      );
    }
    final amount = selected.amount.toDouble();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          selected.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium?.copyWith(
            color: Color(selected.argb),
            fontWeight: FontWeight.bold,
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            formatMoney(amount, currency),
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        Text(
          '${(amount / _total * 100).toStringAsFixed(1)}%',
          style: theme.textTheme.bodySmall?.copyWith(color: muted),
        ),
      ],
    );
  }
}
