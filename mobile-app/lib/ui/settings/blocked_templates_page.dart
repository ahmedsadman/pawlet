import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/category_blocks.dart';
import '../../state/finance_providers.dart';
import '../../utils/time_format.dart';

/// Message templates the user blocked from auto-categorizing, with a way to
/// unblock each one.
class BlockedTemplatesPage extends ConsumerWidget {
  const BlockedTemplatesPage({super.key});

  Future<void> _unblock(
    BuildContext context,
    WidgetRef ref,
    BlockedTemplate t,
  ) async {
    // The snackbar outlives this page, so nothing below may touch [ref].
    final container = ProviderScope.containerOf(context, listen: false);
    final blocks = container.read(categoryBlocksProvider);
    final messenger = ScaffoldMessenger.of(context);
    await blocks.remove(t.key);
    container.invalidate(blockedTemplatesProvider);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text(
            'Unblocked. Messages like this will be learned from your next '
            'pick.',
          ),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              await blocks.add(t);
              container.invalidate(blockedTemplatesProvider);
            },
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final blocked = ref.watch(blockedTemplatesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Blocked templates')),
      body: blocked.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load: $e')),
        data: (items) {
          if (items.isEmpty) return const _Empty();
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'New messages like these are never categorized automatically. '
                'You can still categorize them yourself.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
              const SizedBox(height: 12),
              for (final t in items)
                _BlockedCard(
                  template: t,
                  onUnblock: () => _unblock(context, ref, t),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _BlockedCard extends StatelessWidget {
  const _BlockedCard({required this.template, required this.onUnblock});

  final BlockedTemplate template;
  final VoidCallback onUnblock;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.outline;
    return Card(
      color: theme.colorScheme.surfaceContainerHigh,
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.account_balance_outlined, size: 16, color: muted),
                const SizedBox(width: 8),
                Flexible(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: template.sender,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        TextSpan(
                          text: ' · ${dateLabel(template.messageDate)}',
                          style: TextStyle(color: muted),
                        ),
                      ],
                    ),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(template.content, style: theme.textTheme.bodyMedium),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: onUnblock,
                icon: const Icon(Icons.undo, size: 17),
                label: const Text('Unblock'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.outline;
    return SizedBox.expand(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.check_circle_outline, size: 40, color: muted),
          const SizedBox(height: 8),
          Text(
            'No blocked templates.',
            style: theme.textTheme.bodyMedium?.copyWith(color: muted),
          ),
          Text(
            "Block one from a transaction's category step.",
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(color: muted),
          ),
        ],
      ),
    );
  }
}
