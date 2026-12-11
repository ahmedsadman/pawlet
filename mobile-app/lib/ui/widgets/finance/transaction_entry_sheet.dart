import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/finance/category.dart';
import '../../../models/finance/transaction.dart';
import '../../../state/finance_providers.dart';
import '../../../state/providers.dart';
import '../../../utils/currency_format.dart';
import '../../../utils/time_format.dart';
import '../categories/category_editor_sheet.dart';
import '../categories/category_grid.dart';
import '../keyboard_inset.dart';

/// Opens the "add manual transaction" bottom sheet. Resolves to `true` when a
/// transaction was added (so the caller can refresh), otherwise null.
Future<bool?> showAddTransactionSheet(BuildContext context) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _AddTransactionSheet(),
  );
}

/// Manual transaction form rendered inside a bottom sheet, in two steps.
/// Step 1 collects type, amount, note and date; income saves from there.
/// Expenses continue to step 2 to pick a category and optionally mark the row
/// as a transfer. Manual entries have no backing SMS and no bank.
class _AddTransactionSheet extends ConsumerStatefulWidget {
  const _AddTransactionSheet();

  @override
  ConsumerState<_AddTransactionSheet> createState() =>
      _AddTransactionSheetState();
}

class _AddTransactionSheetState extends ConsumerState<_AddTransactionSheet> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  final _amountFocus = FocusNode();
  int _step = 0;
  int? _categoryId;
  late bool _transfer;
  TxType _type = TxType.expense;
  late DateTime _date;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _date = DateTime.now();
    _transfer = ref.read(settingsRepositoryProvider).manualTransferDefault;
    _amount.addListener(() => setState(() {}));
    // Defer raising the keyboard until the open animation has settled. Focusing
    // during the slide-in (with isScrollControlled) forces the sheet to
    // re-layout for the growing keyboard inset every frame, which janks the
    // open. Waiting past the sheet's enter duration keeps the open smooth.
    Future.delayed(const Duration(milliseconds: 250), () {
      if (mounted) _amountFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      // Preserve the time-of-day so intra-day ordering stays stable.
      setState(
        () => _date = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _date.hour,
          _date.minute,
        ),
      );
    }
  }

  bool get _amountValid {
    final v = double.tryParse(_amount.text.trim());
    return v != null && v > 0;
  }

  void _goToStep(int step) {
    FocusScope.of(context).unfocus();
    setState(() => _step = step);
  }

  Future<void> _addCategory() async {
    final created = await showCategoryEditorSheet(context);
    if (created != null && mounted) setState(() => _categoryId = created.id);
  }

  /// The selected id, or null when the loaded category list no longer has it
  /// (deleted while the sheet was open). While the list is loading or errored
  /// the selection is kept.
  int? _effectiveCategoryId(List<Category>? loaded) {
    final id = _categoryId;
    if (id == null || loaded == null) return id;
    return loaded.any((c) => c.id == id) ? id : null;
  }

  Future<void> _save(int? categoryId) async {
    final isExpense = _type == TxType.expense;
    setState(() => _saving = true);
    try {
      await ref
          .read(financeRepositoryProvider)
          .insertManualTransaction(
            amount: _amount.text.trim(),
            type: isExpense && _transfer ? TxType.transfer : _type,
            date: _date,
            categoryId: isExpense ? categoryId : null,
            note: _note.text.trim().isEmpty ? null : _note.text.trim(),
          );
    } catch (e) {
      // Re-enable the form and surface the failure; keep the sheet open so the
      // user can retry without losing their input.
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not add transaction: $e')));
      return;
    }
    // The row is saved; remembering the switch is best-effort and must not
    // report the save as failed (a retry would duplicate the row).
    if (isExpense) {
      try {
        await ref
            .read(settingsRepositoryProvider)
            .setManualTransferDefault(_transfer);
      } catch (_) {}
    }
    if (!mounted) return;
    refreshAllFinance(ref);
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    // NOTE: this build must NOT read MediaQuery.viewInsets — the keyboard inset
    // is applied by the leaf [KeyboardInset] so only that tiny widget rebuilds
    // per IME-animation frame, not the whole form (which caused show/hide jank).
    return SafeArea(
      // Bottom handled by KeyboardInset (max of IME + nav-bar) to keep the pad
      // monotonic through the keyboard animation.
      bottom: false,
      child: KeyboardInset(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topCenter,
              children: [...previous, ?current],
            ),
            transitionBuilder: (child, animation) => SlideTransition(
              position: Tween(
                begin: Offset(child.key == const ValueKey(1) ? 1 : -1, 0),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
            child: _step == 0 ? _stepOne(theme) : _stepTwo(theme),
          ),
        ),
      ),
    );
  }

  Widget _stepOne(ThemeData theme) {
    final isExpense = _type == TxType.expense;
    return SingleChildScrollView(
      key: const ValueKey(0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Add transaction', style: theme.textTheme.titleMedium),
          const SizedBox(height: 16),
          SegmentedButton<TxType>(
            segments: const [
              ButtonSegment(value: TxType.income, label: Text('Income')),
              ButtonSegment(value: TxType.expense, label: Text('Expense')),
            ],
            selected: {_type},
            onSelectionChanged: (s) => setState(() => _type = s.first),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _amount,
            focusNode: _amountFocus,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              // Digits with at most one decimal point (rejects e.g. "5.0.0").
              TextInputFormatter.withFunction((oldValue, newValue) {
                final t = newValue.text;
                if (t.isEmpty || RegExp(r'^\d*\.?\d*$').hasMatch(t)) {
                  return newValue;
                }
                return oldValue;
              }),
            ],
            decoration: const InputDecoration(
              labelText: 'Amount',
              border: OutlineInputBorder(),
              hintText: 'e.g. 500.00',
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _note,
            maxLength: kNoteMaxLength,
            decoration: const InputDecoration(
              labelText: 'Note (optional)',
              border: OutlineInputBorder(),
            ),
          ),
          Row(
            children: [
              const Icon(Icons.calendar_today, size: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Text(dateLabel(_date), style: theme.textTheme.bodyLarge),
              ),
              TextButton(
                onPressed: _pickDate,
                child: const Text('Change date'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: !_amountValid || _saving
                  ? null
                  : (isExpense ? () => _goToStep(1) : () => _save(null)),
              child: Text(isExpense ? 'Select Category →' : 'Add Transaction'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepTwo(ThemeData theme) {
    final categoriesAsync = ref.watch(categoriesProvider);
    final loaded = categoriesAsync.value;
    final selected = _effectiveCategoryId(loaded);
    final amount = double.tryParse(_amount.text.trim()) ?? 0;
    final screenHeight = MediaQuery.sizeOf(context).height;
    return SingleChildScrollView(
      key: const ValueKey(1),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back),
                onPressed: _saving ? null : () => _goToStep(0),
              ),
              Expanded(
                child: Text(
                  'Expense · ${formatMoney(amount, kBaseCurrency)} · '
                  '${dateLabel(_date)}',
                  style: theme.textTheme.titleMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            // Capped at 40% of the screen, but never so tall that the rest of
            // the step overflows on short screens.
            height: (screenHeight * 0.4).clamp(120.0, 320.0),
            child: loaded != null
                ? _bottomFade(
                    CategoryGrid(
                      categories: loaded,
                      selectedId: selected,
                      onSelected: (id) => setState(() => _categoryId = id),
                      onAddNew: _addCategory,
                    ),
                  )
                : Center(
                    child: categoriesAsync.hasError
                        ? const Text('Could not load categories')
                        : const CircularProgressIndicator(),
                  ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Mark as transfer'),
            subtitle: const Text(
              "Won't count toward income or expense. Use it when the money was "
              'already counted, like spending cash you withdrew from an ATM.',
            ),
            value: _transfer,
            onChanged: (v) => setState(() => _transfer = v),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: selected == null || _saving
                  ? null
                  : () => _save(selected),
              child: const Text('Add Transaction'),
            ),
          ),
        ],
      ),
    );
  }

  /// Fades the bottom edge of a scroll area to hint at more content.
  Widget _bottomFade(Widget child) => ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: (rect) => const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
      stops: [0, 0.9, 1],
    ).createShader(rect),
    child: child,
  );
}
