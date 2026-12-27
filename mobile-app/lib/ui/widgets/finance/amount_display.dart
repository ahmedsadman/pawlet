import 'package:flutter/material.dart';

import '../../../theme/catppuccin_theme.dart';
import '../../../utils/amount_expression.dart';

/// The big number: the typed number while there is no operator, otherwise the
/// live result (`—` when it can't be computed, e.g. division by zero).
String _bigText(String input) {
  if (!hasAmountOperator(input)) {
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
/// With [onTap] it becomes a tappable card (Edit's "tap to change amount"),
/// optionally showing [hint] above the number.
class AmountDisplay extends StatelessWidget {
  const AmountDisplay({
    required this.input,
    required this.currency,
    this.hint,
    this.onTap,
    super.key,
  });

  final String input;
  final String currency;
  final String? hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final f = AppTheme.flavor;
    final theme = Theme.of(context);
    final content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: onTap == null ? 4 : 14,
        vertical: onTap == null ? 10 : 12,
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
            hasAmountOperator(input) ? formatAmountExpression(input) : ' ',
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
                  _bigText(input),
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
    if (onTap == null) return SizedBox(width: double.infinity, child: content);
    return Material(
      color: f.mantle,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(width: double.infinity, child: content),
      ),
    );
  }
}

/// One-line amount shown above the note field while the keypad is hidden:
/// expression (when it has an operator) on the left, result on the right.
/// Tapping it returns to the keypad.
class AmountSummaryRow extends StatelessWidget {
  const AmountSummaryRow({
    required this.input,
    required this.currency,
    required this.onTap,
    super.key,
  });

  final String input;
  final String currency;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final f = AppTheme.flavor;
    final theme = Theme.of(context);
    return Material(
      color: f.mantle,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  hasAmountOperator(input) ? formatAmountExpression(input) : '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: f.subtext0),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        _bigText(input),
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        currency,
                        style: TextStyle(fontSize: 11, color: f.subtext0),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
