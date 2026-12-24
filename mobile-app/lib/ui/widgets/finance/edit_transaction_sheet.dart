import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/finance/transaction.dart';
import '../../../state/finance_providers.dart';
import '../../../utils/currency_format.dart';
import '../../../utils/time_format.dart';
import '../categories/category_avatar.dart';
import '../categories/category_editor_sheet.dart';
import '../categories/category_selection.dart';
import '../categories/category_step.dart';
import '../keyboard_inset.dart';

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
/// bank, when there is one, is read-only.
class EditTransactionSheet extends ConsumerStatefulWidget {
  const EditTransactionSheet({required this.tx, super.key});

  final TransactionItem tx;

  @override
  ConsumerState<EditTransactionSheet> createState() =>
      _EditTransactionSheetState();
}

class _EditTransactionSheetState extends ConsumerState<EditTransactionSheet> {
  late final TextEditingController _amount;
  late final TextEditingController _note;
  late TxType _type;
  int? _categoryId;
  String? _error;
  int _step = 0;

  @override
  void initState() {
    super.initState();
    _amount = TextEditingController(text: widget.tx.normalizedAmount);
    _note = TextEditingController(text: widget.tx.note);
    _type = widget.tx.type;
    _categoryId = widget.tx.categoryId;
    // No auto-focus: the sheet is mostly used to pick a category, so the
    // keyboard only opens when the user taps the amount field.
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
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

  /// Sets the error and returns false when the amount is not a positive number.
  bool _validateAmount() {
    final value = double.tryParse(_amount.text.trim());
    if (value == null || value <= 0) {
      setState(() => _error = 'Enter a valid amount');
      return false;
    }
    return true;
  }

  void _goToStep(int step) {
    if (step == 1 && !_validateAmount()) return;
    FocusScope.of(context).unfocus();
    setState(() => _step = step);
  }

  Future<void> _addCategory() async {
    final created = await showCategoryEditorSheet(context);
    if (created != null && mounted) setState(() => _categoryId = created.id);
  }

  void _save() {
    if (!_validateAmount()) return;
    // Only persist a category that is categorizable for the chosen type and
    // still exists.
    final categoryId = _categorizable
        ? liveCategoryId(ref.read(categoriesProvider), _categoryId)
        : null;
    final note = _note.text.trim();
    Navigator.of(context).pop((
      amount: _amount.text.trim(),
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
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Edit transaction', style: theme.textTheme.titleMedium),
          const SizedBox(height: 16),
          if (bankValue != null) ...[
            InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Bank',
                border: OutlineInputBorder(),
              ),
              child: Text(bankValue, style: theme.textTheme.bodyLarge),
            ),
            const SizedBox(height: 16),
          ],
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
          TextField(
            controller: _note,
            maxLength: kNoteMaxLength,
            decoration: const InputDecoration(
              labelText: 'Note (optional)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          SegmentedButton<TxType>(
            segments: [
              for (final t in TxType.values)
                ButtonSegment(value: t, label: Text(_typeLabel(t))),
            ],
            selected: {_type},
            onSelectionChanged: (s) => setState(() => _type = s.first),
          ),
          if (current != null) ...[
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
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: _categorizable
                ? FilledButton(
                    onPressed: () => _goToStep(1),
                    child: const Text('Select Category →'),
                  )
                : FilledButton.icon(
                    onPressed: _save,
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
    final amount = double.tryParse(_amount.text.trim()) ?? 0;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CategoryStepHeader(
            title:
                '${_typeLabel(_type)} · '
                '${formatMoney(amount, widget.tx.normalizedCurrency)} · '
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
