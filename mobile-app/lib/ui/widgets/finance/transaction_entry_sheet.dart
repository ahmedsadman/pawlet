import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/finance/transaction.dart';
import '../../../state/finance_providers.dart';
import '../../../state/providers.dart';
import '../../../utils/amount_expression.dart';
import '../../../utils/currency_format.dart';
import '../../../utils/time_format.dart';
import '../categories/category_editor_sheet.dart';
import '../categories/category_selection.dart';
import '../categories/category_step.dart';
import '../keyboard_inset.dart';
import 'amount_display.dart';
import 'amount_keypad.dart';
import 'filter_pill_style.dart';
import 'note_pill.dart';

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
/// Step 1 collects type, amount (calculator keypad), note and date; income
/// saves from there. The note is a pill; tapping it swaps the keypad for the
/// system keyboard (note mode), so the two are never shown together.
/// Expenses continue to step 2 to pick a category and optionally mark the row
/// as a transfer. Manual entries have no backing SMS and no bank.
class _AddTransactionSheet extends ConsumerStatefulWidget {
  const _AddTransactionSheet();

  @override
  ConsumerState<_AddTransactionSheet> createState() =>
      _AddTransactionSheetState();
}

class _AddTransactionSheetState extends ConsumerState<_AddTransactionSheet> {
  final _note = TextEditingController();
  String _input = '';
  bool _noteMode = false;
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
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _onKey(String key) =>
      setState(() => _input = applyAmountKey(_input, key));

  void _setNoteMode(bool on) {
    if (!on) FocusScope.of(context).unfocus();
    setState(() => _noteMode = on);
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

  Decimal? get _result => evaluateAmount(_input);

  bool get _amountValid => isSavableAmount(_result);

  void _goToStep(int step) {
    FocusScope.of(context).unfocus();
    setState(() {
      _step = step;
      _noteMode = false;
    });
  }

  Future<void> _addCategory() async {
    final created = await showCategoryEditorSheet(context);
    if (created != null && mounted) setState(() => _categoryId = created.id);
  }

  Future<void> _save(int? categoryId) async {
    final isExpense = _type == TxType.expense;
    setState(() => _saving = true);
    try {
      await ref
          .read(financeRepositoryProvider)
          .insertManualTransaction(
            amount: amountToStorage(_result!),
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
          child: TwoStepSwitcher(
            step: _step,
            first: _stepOne(theme),
            second: _stepTwo(theme),
          ),
        ),
      ),
    );
  }

  Widget _stepOne(ThemeData theme) {
    final isExpense = _type == TxType.expense;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Add transaction', style: theme.textTheme.titleMedium),
          const SizedBox(height: 16),
          SegmentedButton<TxType>(
            expandedInsets: EdgeInsets.zero,
            segments: const [
              ButtonSegment(value: TxType.income, label: Text('Income')),
              ButtonSegment(value: TxType.expense, label: Text('Expense')),
            ],
            selected: {_type},
            onSelectionChanged: (s) => setState(() => _type = s.first),
          ),
          const SizedBox(height: 4),
          if (_noteMode) ..._noteModeBody() else ..._keypadBody(theme),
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

  List<Widget> _keypadBody(ThemeData theme) => [
    AmountDisplay(input: _input, currency: kBaseCurrency),
    AmountKeypad(onKey: _onKey),
    const SizedBox(height: 10),
    Row(
      children: [
        OutlinedButton.icon(
          style: filterPillStyle(
            theme,
            foreground: theme.colorScheme.onSurface,
          ),
          onPressed: _pickDate,
          icon: const Icon(Icons.calendar_today),
          label: Text(dateLabel(_date)),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: NotePill(note: _note.text, onTap: () => _setNoteMode(true)),
        ),
      ],
    ),
  ];

  List<Widget> _noteModeBody() => [
    // Same readout as above the keypad, so only the keypad/keyboard swaps;
    // tapping it brings the keypad back.
    InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _setNoteMode(false),
      child: AmountDisplay(input: _input, currency: kBaseCurrency),
    ),
    const SizedBox(height: 4),
    TextField(
      controller: _note,
      autofocus: true,
      maxLength: kNoteMaxLength,
      keyboardType: TextInputType.text,
      maxLines: null,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _setNoteMode(false),
      decoration: const InputDecoration(
        labelText: 'Note (optional)',
        border: OutlineInputBorder(),
      ),
    ),
  ];

  Widget _stepTwo(ThemeData theme) {
    final categoriesAsync = ref.watch(categoriesProvider);
    final selected = liveCategoryId(categoriesAsync, _categoryId);
    final amount = _result ?? Decimal.zero;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CategoryStepHeader(
            title:
                'Expense · ${formatAmountMoney(amount, kBaseCurrency)} · '
                '${dateLabel(_date)}',
            onBack: _saving ? null : () => _goToStep(0),
          ),
          const SizedBox(height: 8),
          CategoryStepGrid(
            categories: categoriesAsync,
            selectedId: selected,
            onSelected: (id) => setState(() => _categoryId = id),
            onAddNew: _addCategory,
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
}
