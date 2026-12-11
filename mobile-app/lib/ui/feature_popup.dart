import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';

import '../data/app_meta.dart';
import '../data/database.dart';
import '../theme/catppuccin_theme.dart';

/// Shows the one-time "what's new" dialog when the upgrade left the pending
/// flag set. The flag is deleted when the dialog closes, however it closes, so
/// it never shows twice. Resolves true when the dialog was shown.
Future<bool> showFeaturePopupIfPending(
  BuildContext context,
  Database db,
) async {
  if (await readMetaInt(db, AppDatabase.featurePopupPendingKey) != 1) {
    return false;
  }
  if (!context.mounted) return false;
  try {
    await showDialog<void>(
      context: context,
      builder: (_) => const FeaturePopupDialog(),
    );
  } finally {
    await db.delete(
      AppDatabase.metaTable,
      where: 'key = ?',
      whereArgs: [AppDatabase.featurePopupPendingKey],
    );
  }
  return true;
}

class FeaturePopupDialog extends StatelessWidget {
  const FeaturePopupDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final f = AppTheme.flavor;
    final text = Theme.of(context).textTheme;
    return Dialog(
      // Scrolls so large font sizes can't push "Got it" off screen.
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "WHAT'S NEW",
              style: text.labelSmall?.copyWith(
                color: f.mauve,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Track where your money goes',
              style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 20),
            _FeatureRow(
              icon: Icons.sell_outlined,
              color: f.green,
              title: 'Expense categories',
              body:
                  'Long-press any expense to tag it. Manage them in Settings.',
            ),
            _FeatureRow(
              icon: Icons.donut_large_outlined,
              color: f.peach,
              title: 'Stats',
              body: 'See your spending by category in the new Stats tab.',
            ),
            _FeatureRow(
              icon: Icons.add,
              color: f.blue,
              title: 'Manual entries',
              body:
                  'Log cash income and spending with the + button. No bank needed.',
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Got it'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: text.bodySmall?.copyWith(
                    color: AppTheme.flavor.subtext0,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
