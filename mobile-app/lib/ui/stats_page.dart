import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/finance_providers.dart';
import '../state/providers.dart';
import '../utils/date_range.dart';
import 'widgets/finance/date_range_selector.dart';
import 'widgets/stats/category_spend_list.dart';
import 'widgets/stats/spending_donut.dart';

/// The Stats tab: where categorized spending went in a date range.
class StatsPage extends ConsumerStatefulWidget {
  const StatsPage({super.key});

  @override
  ConsumerState<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends ConsumerState<StatsPage> {
  late DateRangePreset _preset;
  int? _selectedId;

  @override
  void initState() {
    super.initState();
    _preset = DateRangePreset.fromKey(
      ref.read(settingsRepositoryProvider).statsRange,
    );
  }

  void _setPreset(DateRangePreset preset) {
    setState(() {
      _preset = preset;
      _selectedId = null;
    });
    ref.read(settingsRepositoryProvider).setStatsRange(preset.key);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spending = ref.watch(
      categorySpendingProvider(resolveDateRange(_preset)),
    );
    final currency = ref.watch(currencyProvider).value?.data ?? '';
    final data = spending.value?.data;
    // A refresh can drop the selected category; then nothing is selected.
    final selectedId =
        data != null && data.any((c) => c.categoryId == _selectedId)
        ? _selectedId
        : null;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Stats',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () async => refreshAllFinance(ref),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: DateRangeSelector(value: _preset, onSelected: _setPreset),
            ),
            const SizedBox(height: 8),
            if (data == null && spending.hasError)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('Could not load stats')),
              )
            else if (data == null)
              const SizedBox(
                height: 280,
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Spending Behavior',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SpendingDonut(
                        data: data,
                        selectedId: selectedId,
                        currency: currency,
                        onSelect: (id) => setState(() => _selectedId = id),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 12,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 16,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: _explanation(theme, data.isEmpty)),
                  ],
                ),
              ),
              CategorySpendList(
                data: data,
                selectedId: selectedId,
                currency: currency,
                onSelect: (id) => setState(() => _selectedId = id),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _explanation(ThemeData theme, bool empty) {
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    const bold = TextStyle(fontWeight: FontWeight.bold);
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          const TextSpan(
            text: 'Only categorized expenses are shown.',
            style: bold,
          ),
          TextSpan(
            text: empty
                ? ' Long-press an expense on Home to give it a category.'
                : ' Leave cash withdrawals uncategorized, and log what you '
                      'spend with that cash as manual entries.',
          ),
        ],
      ),
    );
  }
}
