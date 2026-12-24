import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/finance/transaction.dart';
import '../../../state/finance_providers.dart';
import '../categories/category_chip_row.dart';
import '../categories/category_editor_sheet.dart';
import '../categories/category_selection.dart';
import '../keyboard_inset.dart';

/// What the edit sheet pops with.
typedef EditTransactionResult = ({String amount, TxType type, int? categoryId});

/// Bottom sheet to edit a transaction's category, amount and type. The bank
/// (or note, for bank-less rows) is read-only.
class EditTransactionSheet extends ConsumerStatefulWidget {
  const EditTransactionSheet({required this.tx, super.key});

  final TransactionItem tx;

  @override
  ConsumerState<EditTransactionSheet> createState() =>
      EditTransactionSheetState();
}

class EditTransactionSheetState extends ConsumerState<EditTransactionSheet> {
  late final TextEditingController _amount;
  late TxType _type;
  int? _categoryId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _amount = TextEditingController(text: widget.tx.normalizedAmount);
    _type = widget.tx.type;
    _categoryId = widget.tx.categoryId;
    // No auto-focus: the sheet is mostly used to pick a category, so the
    // keyboard only opens when the user taps the amount field.
  }

  @override
  void dispose() {
    _amount.dispose();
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
    // Only persist a category that is categorizable for the chosen type and
    // still exists.
    final categoryId = _categorizable
        ? liveCategoryId(ref.read(categoriesProvider), _categoryId)
        : null;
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
