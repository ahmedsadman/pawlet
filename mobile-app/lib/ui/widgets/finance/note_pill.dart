import 'package:flutter/material.dart';

import '../../../theme/catppuccin_theme.dart';
import 'filter_pill_style.dart';

/// Compact pill standing in for the note on the keypad screen: "Add note"
/// when empty, otherwise the note on one line, cut off with an ellipsis.
///
/// Place it in a `Flexible` inside a `Row` so it shrinks to the space left;
/// it never wraps or overflows.
class NotePill extends StatelessWidget {
  const NotePill({required this.note, required this.onTap, super.key});

  final String note;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final f = AppTheme.flavor;
    final filled = note.trim().isNotEmpty;
    final base = filterPillStyle(
      theme,
      foreground: theme.colorScheme.onSurface,
    );
    final style = filled
        ? base.copyWith(
            side: WidgetStatePropertyAll(BorderSide(color: f.mauve)),
            backgroundColor: WidgetStatePropertyAll(
              f.mauve.withValues(alpha: 0.12),
            ),
          )
        : base;
    return OutlinedButton(
      style: style,
      onPressed: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.edit_outlined),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              filled ? note : 'Add note',
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
