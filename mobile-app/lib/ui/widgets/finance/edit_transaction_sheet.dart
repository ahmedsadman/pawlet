import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/finance/transaction.dart';
import '../../../state/finance_providers.dart';
import '../../../theme/catppuccin_theme.dart';
import '../../../utils/amount_expression.dart';
import '../../../utils/time_format.dart';
import '../categories/category_avatar.dart';
import '../categories/category_editor_sheet.dart';
import '../categories/category_selection.dart';
import '../categories/category_step.dart';
import '../keyboard_inset.dart';
import 'amount_display.dart';
import 'amount_keypad.dart';
import 'note_pill.dart';

/// What the edit sheet pops with.
typedef EditTransactionResult = ({
  String amount,
  TxType type,
  int? categoryId,
  String? note,
});

/// Bottom sheet to edit a transaction's amount, type, category and note, in two
/// steps like the add sheet. Step 1 holds amount, note and type; rows that can
/// carry a category continue to step 2 to pick it, others save from step 1. The
/// bank, when there is one, is a read-only line.
///
/// The amount opens as a card; tapping it shows the calculator keypad, whose
/// first digit replaces the saved amount while an operator continues from it.
/// The note is a pill that swaps in the system keyboard (note mode).
class EditTransactionSheet extends ConsumerStatefulWidget {
  const EditTransactionSheet({required this.tx, super.key});

  final TransactionItem tx;

  @override
  ConsumerState<EditTransactionSheet> createState() =>
      _EditTransactionSheetState();
}

class _EditTransactionSheetState extends ConsumerState<EditTransactionSheet> {
  late final TextEditingController _note;
  late TxType _type;
  int? _categoryId;
  int _step = 0;

  /// Keypad input, starting from the saved amount rounded to 2 places.
  late String _input;

  /// Whether the keypad has been opened; once it has, step 1 stays on it.
  bool _keypadOpen = false;

  /// The next digit or `.` replaces the saved amount (first keypress only).
  bool _replacePending = true;

  /// Whether any keypad key was pressed.
  bool _touched = false;
  bool _noteMode = false;

  @override
  void initState() {
    super.initState();
    _input = normalizeStoredAmount(widget.tx.normalizedAmount);
    _note = TextEditingController(text: widget.tx.note);
    _type = widget.tx.type;
    _categoryId = widget.tx.categoryId;
    // No auto-focus and no keypad: the sheet is mostly used to pick a
    // category, so the keypad only opens when the user taps the amount.
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _onKey(String key) => setState(() {
    _input = applyAmountKey(_input, key, replace: _replacePending);
    _replacePending = false;
    _touched = true;
  });

  void _leaveNoteMode({bool openKeypad = false}) {
    FocusScope.of(context).unfocus();
    setState(() {
      _noteMode = false;
      if (openKeypad) _keypadOpen = true;
    });
  }

  Decimal? get _result => evaluateAmount(_input);

  /// Same number as saved (or never touched): the original string is kept so
  /// an untouched amount never counts as a change.
  bool get _unchanged =>
      !_touched ||
      _result ==
          evaluateAmount(normalizeStoredAmount(widget.tx.normalizedAmount));

  bool get _amountValid => _unchanged || isSavableAmount(_result);

  String get _amountToSave =>
      _unchanged ? widget.tx.normalizedAmount : amountToStorage(_result!);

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

  void _save() {
    if (!_amountValid) return;
    // Only persist a category that is categorizable for the chosen type and
    // still exists.
    final categoryId = _categorizable
        ? liveCategoryId(ref.read(categoriesProvider), _categoryId)
        : null;
    final note = _note.text.trim();
    Navigator.of(context).pop((
      amount: _amountToSave,
      type: _type,
      categoryId: categoryId,
      note: note.isEmpty ? null : note,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
          child: TwoStepSwitcher(
            step: _categorizable ? _step : 0,
            first: _stepOne(theme),
            second: _stepTwo(theme),
          ),
        ),
      ),
    );
  }

  Widget _stepOne(ThemeData theme) {
    final bankName = widget.tx.bankName;
    // SMS rows without a resolved bank fall back to the sender.
    final bankValue =
        bankName ?? (widget.tx.messageId != null ? widget.tx.sender : null);
    final categories = ref.watch(categoriesProvider).value;
    final current = _categorizable && categories != null
        ? categoryById(categories, _categoryId)
        : null;
    final currency = widget.tx.normalizedCurrency;
    final f = AppTheme.flavor;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Edit transaction', style: theme.textTheme.titleMedium),
          const SizedBox(height: 16),
          if (bankValue != null) ...[
            Row(
              children: [
                Icon(Icons.account_balance, size: 16, color: f.subtext0),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    bankValue,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: f.subtext0,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          if (_noteMode) ...[
            // Same readout as above the keypad, so only the keypad/keyboard
            // swaps; tapping it brings the keypad back.
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _leaveNoteMode(openKeypad: true),
              child: AmountDisplay(input: _input, currency: currency),
            ),
            const SizedBox(height: 4),
            TextField(
              controller: _note,
              autofocus: true,
              maxLength: kNoteMaxLength,
              keyboardType: TextInputType.text,
              maxLines: null,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _leaveNoteMode(),
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                border: OutlineInputBorder(),
              ),
            ),
          ] else ...[
            if (_keypadOpen) ...[
              AmountDisplay(input: _input, currency: currency),
              AmountKeypad(onKey: _onKey),
            ] else
              AmountDisplay(
                input: _input,
                currency: currency,
                hint: 'Tap to change amount',
                onTap: () => setState(() => _keypadOpen = true),
              ),
            const SizedBox(height: 12),
            SegmentedButton<TxType>(
              expandedInsets: EdgeInsets.zero,
              segments: [
                for (final t in TxType.values)
                  ButtonSegment(value: t, label: Text(_typeLabel(t))),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Flexible(
                  child: NotePill(
                    note: _note.text,
                    onTap: () => setState(() => _noteMode = true),
                  ),
                ),
              ],
            ),
            if (current != null && !_keypadOpen) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  CategoryAvatar(
                    iconKey: current.iconKey,
                    color: Color(current.argb),
                    size: 26,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Currently: ${current.name}',
                      style: theme.textTheme.bodyMedium,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ],
          ],
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: _categorizable
                ? FilledButton(
                    onPressed: _amountValid ? () => _goToStep(1) : null,
                    child: const Text('Select Category →'),
                  )
                : FilledButton.icon(
                    onPressed: _amountValid ? _save : null,
                    icon: const Icon(Icons.save),
                    label: const Text('Save'),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _stepTwo(ThemeData theme) {
    final categoriesAsync = ref.watch(categoriesProvider);
    final amount =
        (_unchanged ? Decimal.tryParse(widget.tx.normalizedAmount) : _result) ??
        Decimal.zero;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CategoryStepHeader(
            title:
                '${_typeLabel(_type)} · '
                '${formatAmountMoney(amount, widget.tx.normalizedCurrency)} · '
                '${dateLabel(widget.tx.date)}',
            onBack: () => _goToStep(0),
          ),
          const SizedBox(height: 8),
          CategoryStepGrid(
            categories: categoriesAsync,
            selectedId: liveCategoryId(categoriesAsync, _categoryId),
            onSelected: (id) => setState(() => _categoryId = id),
            onAddNew: _addCategory,
            allowDeselect: true,
          ),
          const SizedBox(height: 8),
          Text(
            'Tap the selected category again to leave it uncategorized.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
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
    );
  }
}
