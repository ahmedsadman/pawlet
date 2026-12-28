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
    this.showDate = true,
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
  // False under a day header: line two then shows just the time of day.
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final when = showDate ? dateTimeLabel(tx.date) : clockLabel(tx.date);
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            // Horizontal room so the press highlight doesn't hug the leading
            // icon and the amount.
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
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
                          // The leading slot already shows the source when
                          // the row is uncategorized.
                          if (tx.isCategorized && tx.isManual)
                            const _MetaIcon(_manual),
                          if (tx.isCategorized && tx.isCreditCard)
                            const _MetaIcon(_card),
                          if (tx.billId != null) const _MetaIcon(_bill),
                          if (tx.isAutoCategorized) const _MetaIcon(_auto),
                          Flexible(
                            child: Text(
                              tx.isTitledByNote ? '${tx.sender} · $when' : when,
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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final source = _source(tx);
    final badge = _badge(tx);
    final Widget base = tx.isCategorized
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
            child: Icon(source.icon, size: 20, color: scheme.outline),
          );
    final name = tx.categoryName ?? source.label;
    final label = badge == null ? name : '$name, ${badge.label}';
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
            if (badge != null)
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
                    color: theme.scaffoldBackgroundColor,
                  ),
                  child: Icon(badge.icon, size: 12, color: scheme.outline),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

typedef _Glyph = ({IconData icon, String label});

const _Glyph _manual = (icon: Icons.edit_outlined, label: 'Manual entry');
const _Glyph _card = (icon: Icons.credit_card_outlined, label: 'Credit card');
const _Glyph _bank = (icon: Icons.account_balance_outlined, label: 'Bank');
const _Glyph _bill = (
  icon: Icons.receipt_long_outlined,
  label: 'Linked to a bill',
);
const _Glyph _auto = (
  icon: Icons.auto_awesome,
  label: 'Categorized automatically',
);

/// Where an uncategorized row came from, in precedence order.
_Glyph _source(TransactionItem tx) => tx.isCreditCard
    ? _card
    : tx.isManual
    ? _manual
    : _bank;

/// The corner badge: paired beats transfer; null for neither.
_Glyph? _badge(TransactionItem tx) => tx.pairedWithId != null
    ? (icon: Icons.link, label: 'paired')
    : tx.type == TxType.transfer
    ? (icon: Icons.sync_alt, label: 'transfer')
    : null;

/// A small muted line-two icon, announced by [glyph]'s label.
class _MetaIcon extends StatelessWidget {
  const _MetaIcon(this.glyph);

  final _Glyph glyph;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 6),
    child: Icon(
      glyph.icon,
      size: 13,
      color: Theme.of(context).colorScheme.outline,
      semanticLabel: glyph.label,
    ),
  );
}
