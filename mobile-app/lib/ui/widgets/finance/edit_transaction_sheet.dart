import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/finance/category.dart';
import '../../../models/finance/transaction.dart';
import '../../../services/categorization/category_key.dart';
import '../../../state/finance_providers.dart';
import '../../../theme/catppuccin_theme.dart';
import '../../../utils/amount_expression.dart';
import '../../../utils/currency_format.dart';
import '../../../utils/time_format.dart';
import '../../settings/blocked_templates_page.dart';
import '../categories/category_avatar.dart';
import '../categories/category_editor_sheet.dart';
import '../categories/category_selection.dart';
import '../categories/category_step.dart';
import '../keyboard_inset.dart';
import 'amount_display.dart';
import 'amount_keypad.dart';
import 'date_pill.dart';
import 'note_mode_editor.dart';
import 'note_pill.dart';

/// What the edit sheet pops with.
typedef EditTransactionResult = ({
  String amount,
  TxType type,
  int? categoryId,
  String? note,
  DateTime date,
  bool blockTemplate,
});

/// Bottom sheet to edit a transaction's amount, type, day, category and note, in
/// two steps like the add sheet. Step 1 holds amount, type, day and note; rows
/// that can carry a category continue to step 2 to pick it, others save from
/// step 1. The bank, when there is one, is a read-only line. The day can only
/// change on manual rows; SMS rows show theirs greyed out.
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
  late DateTime _date = widget.tx.date;
  int _step = 0;

  /// Whether Save will also block this row's message template.
  bool _blockPending = false;

  /// Keypad input, starting from the saved amount rounded to 2 places.
  late String _input;

  /// Whether the keypad has been opened; once it has, step 1 stays on it.
  bool _keypadOpen = false;

  /// The saved amount as the keypad reads it; null when it isn't a number.
  late final Decimal? _original;

  /// Whether any keypad key was pressed. Until then the next digit or `.`
  /// replaces the saved amount.
  bool _touched = false;
  bool _noteMode = false;

  /// Built once: it never changes, so keypresses don't rebuild its keys.
  late final Widget _keypad = AmountKeypad(onKey: _onKey);

  @override
  void initState() {
    super.initState();
    _input = normalizeStoredAmount(widget.tx.normalizedAmount);
    _original = evaluateAmount(_input);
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
    _input = applyAmountKey(_input, key, replace: !_touched);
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
  bool get _unchanged => !_touched || _result == _original;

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
      date: _date,
      blockTemplate: _blockPending,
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
          if (_noteMode)
            NoteModeEditor(
              input: _input,
              currency: currency,
              controller: _note,
              onTapAmount: () => _leaveNoteMode(openKeypad: true),
              onDone: _leaveNoteMode,
            )
          else
            ..._amountBody(theme, current, currency),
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

  /// Step 1 outside note mode: the amount (card, or readout + keypad once
  /// opened), type, note pill and, while the keypad is closed, the category.
  List<Widget> _amountBody(
    ThemeData theme,
    Category? current,
    String currency,
  ) => [
    if (_keypadOpen) ...[
      AmountDisplay(input: _input, currency: currency),
      _keypad,
    ] else
      AmountDisplay(
        input: _input,
        currency: currency,
        hint: 'Tap to change amount',
        card: true,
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
      onSelectionChanged: (s) => setState(() {
        _type = s.first;
        if (!_categorizable && _blockPending) _setBlockPending(false);
      }),
    ),
    const SizedBox(height: 10),
    Row(
      children: [
        DatePill(
          date: _date,
          onChanged: widget.tx.isManual
              ? (d) => setState(() => _date = d)
              : null,
        ),
        const SizedBox(width: 8),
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
          if (widget.tx.isAutoCategorized) ...[
            const SizedBox(width: 6),
            const _AutoNote('Set automatically', leadingDot: true),
          ],
        ],
      ),
    ],
  ];

  /// Whether the category shown is the one the app picked, still untouched.
  bool get _showingAutoPick =>
      widget.tx.isAutoCategorized && _categoryId == widget.tx.categoryId;

  /// Whether this SMS expense's template is already blocked. A template still
  /// loading counts as not blocked.
  bool get _templateBlocked {
    final content = widget.tx.message?.content;
    if (content == null || _type != TxType.expense) return false;
    final key = categoryKey(content);
    if (key == null) return false;
    final blocked = ref.watch(blockedTemplatesProvider).value;
    return blocked != null && blocked.any((b) => b.key == key);
  }

  void _setBlockPending(bool pending) => setState(() {
    _blockPending = pending;
    _categoryId = pending ? null : widget.tx.categoryId;
  });

  /// The line under the grid: what the app did (or won't do) and the control
  /// that goes with it, else the deselect hint.
  Widget _stepTwoNote(ThemeData theme) {
    const blockedText = "Messages like this aren't auto-categorized.";
    if (_blockPending) {
      return Row(
        children: [
          const Expanded(
            child: _AutoNote(blockedText, icon: Icons.block, expand: true),
          ),
          TextButton(
            onPressed: () => _setBlockPending(false),
            child: const Text('Undo'),
          ),
        ],
      );
    }
    if (_showingAutoPick) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _AutoNote(
            'Category was selected automatically based on previous data',
            expand: true,
          ),
          TextButton.icon(
            onPressed: () => _setBlockPending(true),
            icon: const Icon(Icons.block, size: 16),
            label: const Text("Don't auto-categorize messages like this"),
          ),
        ],
      );
    }
    if (_templateBlocked) {
      return Row(
        children: [
          const Expanded(
            child: _AutoNote(blockedText, icon: Icons.block, expand: true),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const BlockedTemplatesPage(),
              ),
            ),
            child: const Text('Blocked templates →'),
          ),
        ],
      );
    }
    return Text(
      'Tap the selected category again to leave it uncategorized.',
      style: theme.textTheme.bodySmall,
    );
  }

  Widget _stepTwo(ThemeData theme) {
    final categoriesAsync = ref.watch(categoriesProvider);
    final amount =
        ((_unchanged
                    ? Decimal.tryParse(widget.tx.normalizedAmount)
                    : _result) ??
                Decimal.zero)
            .toDouble();
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CategoryStepHeader(
            title:
                '${_typeLabel(_type)} · '
                '${formatMoney(amount, widget.tx.normalizedCurrency)} · '
                '${dateLabel(_date)}',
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
          _stepTwoNote(theme),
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

/// A small "the app did this" line: sparkle icon and muted text, optionally
/// led by a decorative dot. [expand] lets the text take the row's width.
class _AutoNote extends StatelessWidget {
  const _AutoNote(
    this.text, {
    this.icon = Icons.auto_awesome,
    this.leadingDot = false,
    this.expand = false,
  });

  final String text;
  final IconData icon;
  final bool leadingDot;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.outline;
    final label = Text(
      text,
      style: theme.textTheme.bodySmall?.copyWith(color: color),
    );
    return Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      children: [
        if (leadingDot) ...[
          ExcludeSemantics(
            child: Text(
              '·',
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
          const SizedBox(width: 4),
        ],
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 4),
        if (expand) Expanded(child: label) else label,
      ],
    );
  }
}
