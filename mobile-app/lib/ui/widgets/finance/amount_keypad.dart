import 'package:flutter/material.dart';

import '../../../theme/catppuccin_theme.dart';
import '../../../utils/amount_expression.dart';

/// Calculator keypad for the transaction amount: digits, `.`, backspace and
/// `÷ × − +` in one rounded panel. Reports each press as a key id
/// (see [applyAmountKey]); each key is keyed `amount-key-<id>`.
class AmountKeypad extends StatelessWidget {
  const AmountKeypad({required this.onKey, super.key});

  final ValueChanged<String> onKey;

  static const _rows = [
    ['7', '8', '9', '/'],
    ['4', '5', '6', '*'],
    ['1', '2', '3', '-'],
    ['.', '0', kAmountKeyBackspace, '+'],
  ];

  static const _glyphs = {'/': '÷', '*': '×', '-': '−', '+': '+'};

  @override
  Widget build(BuildContext context) {
    final f = AppTheme.flavor;
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: f.surface0,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final row in _rows)
            Row(
              children: [
                for (final id in row) Expanded(child: _key(context, id)),
              ],
            ),
        ],
      ),
    );
  }

  Widget _key(BuildContext context, String id) {
    final f = AppTheme.flavor;
    final operator = _glyphs[id];
    final Widget label = id == kAmountKeyBackspace
        ? Icon(Icons.backspace_outlined, size: 22, color: f.text)
        : Text(
            operator ?? id,
            style: TextStyle(
              fontSize: 22,
              color: operator != null ? f.mauve : f.text,
            ),
          );
    final button = InkWell(
      key: ValueKey('amount-key-$id'),
      borderRadius: BorderRadius.circular(12),
      onTap: () => onKey(id),
      child: SizedBox(height: 52, child: Center(child: label)),
    );
    return id == kAmountKeyBackspace
        ? Tooltip(message: 'Delete', child: button)
        : button;
  }
}
