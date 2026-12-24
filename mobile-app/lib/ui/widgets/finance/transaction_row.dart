import 'package:flutter/material.dart';

import '../../../models/finance/transaction.dart';
import '../../../utils/time_format.dart';
import '../categories/category_avatar.dart';
import '../expand_reveal.dart';
import 'amount_text.dart';
import 'backing_message.dart';

/// A transaction list row. Tapping toggles an expanded panel showing the
/// backing SMS message (and its paired counterpart for transfers). Manual rows
/// (no backing SMS) do not expand.
class TransactionRow extends StatelessWidget {
  const TransactionRow({
    required this.tx,
    required this.currency,
    required this.expanded,
    required this.onTap,
    this.onLongPress,
    super.key,
  });

  final TransactionItem tx;
  final String currency;
  final bool expanded;
  // Null disables expansion (e.g. while balances are hidden, so the backing SMS
  // — which usually contains the amount — can't be revealed).
  final VoidCallback? onTap;
  // Long-press opens the change-type sheet; independent of [onTap]/hidden.
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final categorized = tx.categoryName != null;
    Widget metaIcon(IconData icon, String label) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Icon(
        icon,
        size: 13,
        color: theme.colorScheme.outline,
        semanticLabel: label,
      ),
    );
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Leading(tx: tx),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tx.title,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        key: const ValueKey('tx-meta'),
                        children: [
                          if (categorized && tx.isManual)
                            metaIcon(Icons.edit_outlined, 'Manual entry'),
                          if (categorized && tx.isCreditCard)
                            metaIcon(Icons.credit_card_outlined, 'Credit card'),
                          if (tx.billId != null)
                            metaIcon(
                              Icons.receipt_long_outlined,
                              'Linked to a bill',
                            ),
                          Flexible(
                            child: Text(
                              dateTimeLabel(tx.date),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.outline,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AmountText(
                  amount: tx.normalizedAmount,
                  currency: currency,
                  type: tx.type,
                ),
              ],
            ),
          ),
        ),
        ExpandReveal(
          expanded: expanded && tx.hasSmsText,
          child: _MessagePanel(tx: tx),
        ),
        const Divider(height: 1),
      ],
    );
  }
}

class _MessagePanel extends StatelessWidget {
  const _MessagePanel({required this.tx});

  final TransactionItem tx;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (tx.message case final message?) BackingMessage(message),
          if (tx.pairedMessage case final paired?) ...[
            if (tx.message != null) const SizedBox(height: 12),
            BackingMessage(paired),
          ],
        ],
      ),
    );
  }
}

/// The 38px leading slot: the category avatar, or a neutral source icon when
/// uncategorized, with a link / transfer badge on the bottom-right corner.
class _Leading extends StatelessWidget {
  const _Leading({required this.tx});

  final TransactionItem tx;

  static const _size = 38.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final badgeIcon = tx.pairedWithId != null
        ? Icons.link
        : tx.type == TxType.transfer
        ? Icons.sync_alt
        : null;
    final Widget base = tx.categoryName != null
        ? CategoryAvatar(
            iconKey: tx.categoryIcon,
            color: Color(tx.categoryArgb ?? scheme.outline.toARGB32()),
            size: _size,
          )
        : Container(
            width: _size,
            height: _size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: scheme.surfaceContainerHighest,
            ),
            child: Icon(
              tx.isCreditCard
                  ? Icons.credit_card_outlined
                  : tx.isManual
                  ? Icons.edit_outlined
                  : Icons.account_balance_outlined,
              size: 20,
              color: scheme.outline,
            ),
          );
    final badgeLabel = tx.pairedWithId != null
        ? 'paired'
        : tx.type == TxType.transfer
        ? 'transfer'
        : null;
    final label = [
      tx.categoryName ??
          (tx.isCreditCard
              ? 'Credit card'
              : tx.isManual
              ? 'Manual entry'
              : 'Bank'),
      ?badgeLabel,
    ].join(', ');
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: SizedBox(
        key: const ValueKey('tx-leading'),
        width: _size,
        height: _size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            base,
            if (badgeIcon != null)
              Positioned(
                right: -4,
                bottom: -4,
                child: Container(
                  key: const ValueKey('tx-badge'),
                  width: 18,
                  height: 18,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Theme.of(context).scaffoldBackgroundColor,
                  ),
                  child: Icon(badgeIcon, size: 12, color: scheme.outline),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
