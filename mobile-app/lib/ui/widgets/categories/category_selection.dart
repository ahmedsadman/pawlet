import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/finance/category.dart';

/// The selected category [id] to keep, given the current category list.
///
/// Drops [id] only when the list has loaded and lacks it — the category was
/// deleted elsewhere. While the list is loading, reloading or errored the
/// selection is kept: a reload still holds the previous list, which lacks a
/// category just created with "+ New".
int? liveCategoryId(AsyncValue<List<Category>> categories, int? id) {
  if (id == null || categories.isLoading || categories.hasError) return id;
  final loaded = categories.value;
  if (loaded == null) return id;
  return loaded.any((c) => c.id == id) ? id : null;
}

/// The category with [id] in [categories], or null when absent or [id] is null.
Category? categoryById(List<Category> categories, int? id) =>
    id == null ? null : categories.where((c) => c.id == id).firstOrNull;
