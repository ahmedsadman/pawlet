import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/finance_repository.dart';
import '../../../models/finance/transaction.dart';
import '../../../models/finance/transactions_page.dart';
import '../../../models/finance/tx_query.dart';
import '../../../state/finance_providers.dart';
import '../../../state/providers.dart';
import '../../../theme/catppuccin_theme.dart';
import '../../../utils/currency_format.dart';
import '../../../utils/date_range.dart';
import '../hint_banner.dart';
import '../pagination_bar.dart';
import '../section_header.dart';
import '../skeleton.dart';
import 'date_range_selector.dart';
import 'day_header.dart';
import 'edit_transaction_sheet.dart';
import 'filter_pill_style.dart';
import 'effective_range_text.dart';
import 'finance_placeholders.dart';
import 'transaction_row.dart';
import 'type_filter.dart';

const _defaultPreset = DateRangePreset.thisMonth;
const _defaultSort = 'date-desc';
const _pageSize = 10;

const _sortOptions = {
  'date-desc': 'Newest first',
  'date-asc': 'Oldest first',
  'amount-desc': 'Highest amount',
  'amount-asc': 'Lowest amount',
};

/// Compact outlined pill showing the current sort, matching the date range
/// pill. The caret sits right after the label; tapping opens the sort menu.
class _SortPill extends StatelessWidget {
  const _SortPill({required this.value, required this.onSelected});

  final String value;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return MenuAnchor(
      menuChildren: [
        for (final entry in _sortOptions.entries)
          MenuItemButton(
            onPressed: () {
              if (entry.key != value) onSelected(entry.key);
            },
            child: Text(entry.value),
          ),
      ],
      builder: (context, controller, _) => OutlinedButton(
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        style: filterPillStyle(
          theme,
          foreground: theme.colorScheme.onSurface,
          padding: const EdgeInsets.only(left: 10, right: 8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.sort, size: 14, color: muted),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                _sortOptions[value]!,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Icon(Icons.arrow_drop_down, size: 18, color: muted),
          ],
        ),
      ),
    );
  }
}

/// Paginated, filterable transaction list with income/expense totals.
class TransactionsSection extends ConsumerStatefulWidget {
  const TransactionsSection({super.key});

  @override
  ConsumerState<TransactionsSection> createState() =>
      _TransactionsSectionState();
}

class _TransactionsSectionState extends ConsumerState<TransactionsSection> {
  late DateRangePreset _preset;
  late List<TxType> _types;
  late String _sortKey;
  int _page = 1;
  int? _expandedId;
  // Rows in the last loaded page, so the loading skeleton matches the count and
  // the list doesn't jump when paging. Starts at a full page.
  int _lastCount = _pageSize;
  // Seeded from the pref; drives the one-time long-press hint.
  late bool _hintSeen;

  @override
  void initState() {
    super.initState();
    // Restore the last-used filters (defaults on first run).
    final repo = ref.read(settingsRepositoryProvider);
    _preset = DateRangePreset.fromKey(repo.txRange, fallback: _defaultPreset);
    _types = repo.txTypes.map(TxType.fromValue).toList();
    final sort = repo.txSort;
    _sortKey = _sortOptions.containsKey(sort) ? sort! : _defaultSort;
    _hintSeen = repo.txTypeHintSeen;
  }

  void _markHintSeen() {
    if (_hintSeen) return;
    setState(() => _hintSeen = true);
    ref.read(settingsRepositoryProvider).setTxTypeHintSeen(true);
  }

  /// Long-press handler: edit the transaction's amount, type, category, note
  /// and (manual rows only) day in a bottom sheet, persist, then refresh so
  /// totals/trends recompute. Also retires the one-time hint.
  Future<void> _editTransaction(TransactionItem tx) async {
    _markHintSeen();
    final result = await showModalBottomSheet<EditTransactionResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => EditTransactionSheet(tx: tx),
    );
    if (result == null) return;
    // Saving an auto-categorized row as is still confirms the pick.
    if (!tx.isAutoCategorized &&
        !result.blockTemplate &&
        result.amount == tx.normalizedAmount &&
        result.type == tx.type &&
        result.categoryId == tx.categoryId &&
        result.note == tx.note &&
        result.date == tx.date) {
      return;
    }
    try {
      await ref
          .read(financeRepositoryProvider)
          .updateTransaction(
            tx.id,
            amount: result.amount,
            type: result.type,
            categoryId: result.categoryId,
            note: result.note,
            date: result.date,
            blockTemplate: result.blockTemplate,
          );
    } on NoteTooLongException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save: the note is too long')),
      );
      return;
    }
    if (!mounted) return;
    refreshAllFinance(ref);
  }

  void _persistFilters() {
    final repo = ref.read(settingsRepositoryProvider);
    repo.setTxRange(_preset.key);
    repo.setTxTypes(_types.map((t) => t.value).toList());
    repo.setTxSort(_sortKey);
  }

  bool get _isDefault =>
      _preset == _defaultPreset && _types.isEmpty && _sortKey == _defaultSort;

  /// `date` or `amount`, from a sort key like `date-desc`.
  String get _sortField => _sortKey.split('-').first;

  TxQuery get _query {
    final range = resolveDateRange(_preset);
    final parts = _sortKey.split('-');
    return TxQuery(
      page: _page,
      pageSize: _pageSize,
      from: range.from,
      to: range.to,
      types: _types,
      sortBy: parts[0],
      sortDir: parts[1],
    );
  }

  void _resetToFirstPage(VoidCallback apply) {
    setState(() {
      apply();
      _page = 1;
      _expandedId = null;
    });
    _persistFilters();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(txRangeRequestProvider, (_, oldest) {
      if (oldest == null) return;
      _resetToFirstPage(() {
        _preset = coveringPreset(_preset, oldest);
        if (_types.isNotEmpty && !_types.contains(TxType.expense)) _types = [];
      });
      ref.read(txRangeRequestProvider.notifier).clear();
    });
    final currency = ref.watch(currencyProvider).value?.data ?? '';
    final async = ref.watch(transactionsProvider(_query));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionHeader('Transactions'),
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: EffectiveRangeText(_preset),
                  ),
                ],
              ),
            ),
            if (!_isDefault)
              TextButton.icon(
                onPressed: () => _resetToFirstPage(() {
                  _preset = _defaultPreset;
                  _types = const [];
                  _sortKey = _defaultSort;
                }),
                icon: const Icon(Icons.restart_alt, size: 16),
                label: const Text('Reset'),
              ),
          ],
        ),
        Row(
          children: [
            // Flexible so long labels (or a large font scale) ellipsize
            // instead of overflowing the row.
            Flexible(
              child: DateRangeSelector(
                value: _preset,
                onSelected: (p) => _resetToFirstPage(() => _preset = p),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: _SortPill(
                value: _sortKey,
                onSelected: (key) => _resetToFirstPage(() => _sortKey = key),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TypeFilter(
          selected: _types,
          onChanged: (types) => _resetToFirstPage(() => _types = types),
        ),
        const SizedBox(height: 12),
        async.when(
          skipLoadingOnReload: true,
          loading: () => TransactionRowsSkeleton(count: _lastCount),
          error: (_, _) => const FinanceError('Could not load transactions.'),
          data: (result) {
            if (!async.isLoading) _syncPage(result.data.page);
            _lastCount = result.data.transactions.isEmpty
                ? _pageSize
                : result.data.transactions.length;
            return _content(result.data, currency);
          },
        ),
      ],
    );
  }

  static bool _sameDay(TransactionItem a, TransactionItem b) =>
      startOfDay(a.date) == startOfDay(b.date);

  Widget _dayHeader(
    TransactionsPage page,
    TransactionItem tx,
    String currency,
  ) {
    final day = startOfDay(tx.date);
    return DayHeader(day: day, net: page.dayNets[day], currency: currency);
  }

  Widget _content(TransactionsPage page, String currency) {
    // Day groups only make sense when rows are in date order.
    final grouped = _sortField == 'date';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Totals(page: page, currency: currency),
        const SizedBox(height: 8),
        if (page.transactions.isEmpty)
          const EmptyHint('No transactions in selected range.')
        else ...[
          if (!_hintSeen) ...[
            HintBanner(
              'Tip: long-press a transaction to categorize or edit it.',
              onDismiss: _markHintSeen,
            ),
            const SizedBox(height: 8),
          ],
          for (final (i, tx) in page.transactions.indexed) ...[
            if (grouped && (i == 0 || !_sameDay(page.transactions[i - 1], tx)))
              _dayHeader(page, tx, currency),
            TransactionRow(
              tx: tx,
              currency: currency,
              expanded: _expandedId == tx.id,
              showDate: !grouped,
              // No tap target for rows with no SMS text to reveal (manual rows,
              // or an SMS row gone missing).
              onTap: !tx.hasSmsText
                  ? null
                  : () => setState(
                      () => _expandedId = _expandedId == tx.id ? null : tx.id,
                    ),
              onLongPress: () => _editTransaction(tx),
            ),
          ],
        ],
        if (page.totalPages > 1)
          PaginationBar(
            page: page.page,
            totalPages: page.totalPages,
            onChange: _goToPage,
          ),
      ],
    );
  }

  /// The repository clamps an out-of-range page; adopt its page so the next
  /// reload doesn't jump back to the stale one. Deferred: no setState in build.
  void _syncPage(int page) {
    if (page == _page) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && page != _page) setState(() => _page = page);
    });
  }

  void _goToPage(int page) => setState(() {
    _page = page;
    _expandedId = null;
  });
}

class _Totals extends StatelessWidget {
  const _Totals({required this.page, required this.currency});

  final TransactionsPage page;
  final String currency;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _TotalBox(
            label: 'Income',
            value: formatMoney(
              double.tryParse(page.totals.income) ?? 0,
              currency,
            ),
            color: AppTheme.income,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _TotalBox(
            label: 'Expense',
            value: formatMoney(
              double.tryParse(page.totals.expense) ?? 0,
              currency,
            ),
            color: AppTheme.expense,
          ),
        ),
      ],
    );
  }
}

class _TotalBox extends StatelessWidget {
  const _TotalBox({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(color: color),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: theme.textTheme.titleSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}
