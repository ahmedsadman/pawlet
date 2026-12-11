import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/finance/transaction.dart';
import '../../../models/finance/transactions_page.dart';
import '../../../models/finance/tx_query.dart';
import '../../../state/finance_providers.dart';
import '../../../state/providers.dart';
import '../../../theme/catppuccin_theme.dart';
import '../../../utils/currency_format.dart';
import '../../../utils/date_range.dart';
import '../categories/category_chip_row.dart';
import '../categories/category_editor_sheet.dart';
import '../hint_banner.dart';
import '../keyboard_inset.dart';
import '../pagination_bar.dart';
import '../section_header.dart';
import '../skeleton.dart';
import 'date_range_selector.dart';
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

  /// Long-press handler: edit the transaction's amount, type and category in a
  /// bottom sheet (the bank/note is read-only), persist, then refresh so totals/trends
  /// recompute. Also retires the one-time hint.
  Future<void> _editTransaction(TransactionItem tx) async {
    _markHintSeen();
    final result =
        await showModalBottomSheet<
          ({String amount, TxType type, int? categoryId})
        >(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (context) => _EditTransactionSheet(tx: tx),
        );
    if (result == null) return;
    if (result.amount == tx.normalizedAmount &&
        result.type == tx.type &&
        result.categoryId == tx.categoryId) {
      return;
    }
    await ref
        .read(financeRepositoryProvider)
        .updateTransaction(
          tx.id,
          amount: result.amount,
          type: result.type,
          categoryId: result.categoryId,
        );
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
            const Expanded(child: SectionHeader('Transactions')),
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
            DateRangeSelector(
              value: _preset,
              onSelected: (p) => _resetToFirstPage(() => _preset = p),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButton<String>(
                value: _sortKey,
                isExpanded: true,
                underline: const SizedBox.shrink(),
                items: [
                  for (final entry in _sortOptions.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) {
                    _resetToFirstPage(() => _sortKey = value);
                  }
                },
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
            _lastCount = result.data.transactions.isEmpty
                ? _pageSize
                : result.data.transactions.length;
            return _content(result.data, currency);
          },
        ),
      ],
    );
  }

  Widget _content(TransactionsPage page, String currency) {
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
          for (final tx in page.transactions)
            TransactionRow(
              tx: tx,
              currency: currency,
              expanded: _expandedId == tx.id,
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
        if (page.totalPages > 1)
          PaginationBar(
            page: page.page,
            totalPages: page.totalPages,
            onChange: _goToPage,
          ),
      ],
    );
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

/// Bottom sheet to edit a transaction's category, amount and type. The bank
/// (or note, for bank-less rows) is read-only.
class _EditTransactionSheet extends ConsumerStatefulWidget {
  const _EditTransactionSheet({required this.tx});

  final TransactionItem tx;

  @override
  ConsumerState<_EditTransactionSheet> createState() =>
      _EditTransactionSheetState();
}

class _EditTransactionSheetState extends ConsumerState<_EditTransactionSheet> {
  late final TextEditingController _amount;
  final _amountFocus = FocusNode();
  late TxType _type;
  int? _categoryId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _amount = TextEditingController(text: widget.tx.normalizedAmount);
    _type = widget.tx.type;
    _categoryId = widget.tx.categoryId;
    // Defer the keyboard until the open animation settles; focusing mid-slide
    // (with isScrollControlled) re-lays out the sheet per frame and janks the
    // open. See transaction_entry_sheet.dart for the same treatment.
    Future.delayed(const Duration(milliseconds: 250), () {
      if (mounted) _amountFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _amount.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  String _typeLabel(TxType t) => switch (t) {
    TxType.income => 'Income',
    TxType.expense => 'Expense',
    TxType.transfer => 'Transfer',
  };

  bool get _categorizable => isCategorizable(
    type: _type,
    messageId: widget.tx.messageId,
    bankId: widget.tx.bankId,
  );

  Future<void> _addCategory() async {
    final created = await showCategoryEditorSheet(context);
    if (created != null && mounted) setState(() => _categoryId = created.id);
  }

  void _save() {
    final text = _amount.text.trim();
    final value = double.tryParse(text);
    if (value == null || value <= 0) {
      setState(() => _error = 'Enter a valid amount');
      return;
    }
    // Only persist a category that is categorizable for the chosen type. If the
    // list is loaded and lacks the id it was deleted elsewhere, so drop it; if
    // the list is unavailable (loading, reloading or error) pass the selection
    // through. A reload still holds the previous list, which lacks a category
    // just created with "+ New".
    final async = ref.read(categoriesProvider);
    final categories = async.isLoading || async.hasError ? null : async.value;
    final stale =
        categories != null && !categories.any((c) => c.id == _categoryId);
    final categoryId = _categorizable && !stale ? _categoryId : null;
    Navigator.of(
      context,
    ).pop((amount: text, type: _type, categoryId: categoryId));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bankName = widget.tx.bankName;
    final note = widget.tx.note;
    // SMS rows without a resolved bank fall back to the sender.
    final bankValue =
        bankName ?? (widget.tx.messageId != null ? widget.tx.sender : null);
    final readOnlyLabel = bankValue != null ? 'Bank' : 'Note';
    final readOnlyValue = bankValue ?? note;
    final categories = ref.watch(categoriesProvider).value;
    // Keyboard inset applied by the leaf KeyboardInset so a show/hide rebuilds
    // only that widget (not this form), keeping the resize smooth.
    return SafeArea(
      // Bottom handled by KeyboardInset (max of IME + nav-bar) to keep the pad
      // monotonic through the keyboard animation.
      bottom: false,
      child: KeyboardInset(
        child: Padding(
          padding: const EdgeInsets.only(
            left: 16,
            right: 16,
            top: 8,
            bottom: 16,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Edit transaction', style: theme.textTheme.titleMedium),
                const SizedBox(height: 16),
                if (categories != null && _categorizable) ...[
                  Text('Expense category', style: theme.textTheme.labelLarge),
                  const SizedBox(height: 8),
                  CategoryChipRow(
                    categories: categories,
                    selectedId: _categoryId,
                    onChanged: (id) => setState(() => _categoryId = id),
                    onAddNew: _addCategory,
                  ),
                  const SizedBox(height: 16),
                ],
                if (readOnlyValue != null) ...[
                  InputDecorator(
                    decoration: InputDecoration(
                      labelText: readOnlyLabel,
                      border: const OutlineInputBorder(),
                    ),
                    child: Text(
                      readOnlyValue,
                      style: theme.textTheme.bodyLarge,
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                TextField(
                  controller: _amount,
                  focusNode: _amountFocus,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Amount',
                    border: const OutlineInputBorder(),
                    errorText: _error,
                    suffixText: widget.tx.normalizedCurrency,
                  ),
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                ),
                const SizedBox(height: 16),
                SegmentedButton<TxType>(
                  segments: [
                    for (final t in TxType.values)
                      ButtonSegment(value: t, label: Text(_typeLabel(t))),
                  ],
                  selected: {_type},
                  onSelectionChanged: (s) => setState(() => _type = s.first),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _save,
                    icon: const Icon(Icons.save),
                    label: const Text('Save'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
