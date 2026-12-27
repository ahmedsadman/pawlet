import 'package:flutter/material.dart';

import '../../../theme/catppuccin_theme.dart';
import '../../../utils/amount_expression.dart';

/// The big number: the typed number while there is no operator, otherwise the
/// live result (`—` when it can't be computed, e.g. division by zero).
String _bigText(String input, bool hasOperator) {
  if (!hasOperator) {
    return input.isEmpty ? '0' : formatAmountExpression(input);
  }
  final result = evaluateAmount(input);
  return result == null ? '—' : formatAmountValue(result);
}

/// Right-aligned amount readout for the calculator keypad: the expression
/// (once it has an operator) above the large live result, with the currency.
/// The expression line's space is reserved even when empty, so the readout's
/// height never changes while typing.
/// The result is neutral text for every transaction type.
///
/// [onTap] makes it tappable. With [card] it sits on a padded card (Edit's
/// "tap to change amount"), optionally showing [hint] above the number;
/// without, it looks exactly like the readout above the keypad.
class AmountDisplay extends StatelessWidget {
  const AmountDisplay({
    required this.input,
    required this.currency,
    this.hint,
    this.onTap,
    this.card = false,
    super.key,
  });

  final String input;
  final String currency;
  final String? hint;
  final VoidCallback? onTap;
  final bool card;

  @override
  Widget build(BuildContext context) {
    final f = AppTheme.flavor;
    final theme = Theme.of(context);
    final hasOperator = hasAmountOperator(input);
    final content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: card ? 14 : 4,
        vertical: card ? 12 : 10,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hint != null)
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Icon(Icons.edit_outlined, size: 13, color: f.overlay1),
                const SizedBox(width: 4),
                Text(hint!, style: TextStyle(fontSize: 12, color: f.overlay1)),
              ],
            ),
          // Always laid out (blank without an operator) so the first operator
          // doesn't grow the sheet.
          Text(
            hasOperator ? formatAmountExpression(input) : ' ',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 16, color: f.subtext0),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  _bigText(input, hasOperator),
                  style: TextStyle(
                    fontSize: 36,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  currency,
                  style: TextStyle(fontSize: 14, color: f.subtext0),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    final body = SizedBox(width: double.infinity, child: content);
    if (onTap == null) return body;
    final radius = BorderRadius.circular(card ? 16 : 12);
    final tappable = InkWell(borderRadius: radius, onTap: onTap, child: body);
    if (!card) return tappable;
    return Material(
      color: f.mantle,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: tappable,
    );
  }
}
