import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/finance/category.dart';
import '../../state/finance_providers.dart';
import '../../state/providers.dart';
import '../widgets/categories/category_editor_sheet.dart';
import '../widgets/confirm_dialog.dart';

/// Settings → Expense Categories: add, edit (tap a row) or delete categories.
class ExpenseCategoriesPage extends ConsumerWidget {
  const ExpenseCategoriesPage({super.key});

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    Category category,
  ) async {
    final ok = await confirmDialog(
      context,
      title: 'Delete "${category.name}"?',
      message:
          'Transactions in this category will be unlinked and become '
          "uncategorized. This can't be undone.",
      confirmLabel: 'Delete',
    );
    if (!ok) return;
    await ref.read(categoriesRepositoryProvider).delete(category.id);
    refreshAllFinance(ref);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = ref.watch(categoriesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Expense Categories')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showCategoryEditorSheet(context),
        icon: const Icon(Icons.add),
        label: const Text('Add category'),
      ),
      body: categories.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => const Center(child: Text('Could not load categories')),
        data: (rows) => ListView(
          padding: const EdgeInsets.only(bottom: 88),
          children: [
            for (final c in rows)
              ListTile(
                key: ValueKey(c.id),
                leading: Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: Color(c.argb),
                    shape: BoxShape.circle,
                  ),
                ),
                title: Text(c.name),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: 'Delete ${c.name}',
                  onPressed: () => _delete(context, ref, c),
                ),
                onTap: () => showCategoryEditorSheet(context, existing: c),
              ),
          ],
        ),
      ),
    );
  }
}
