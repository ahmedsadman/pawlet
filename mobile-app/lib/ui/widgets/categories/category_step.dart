import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/finance/category.dart';
import '../bottom_fade.dart';
import 'category_grid.dart';

/// Slides between the two steps of the add/edit transaction sheets: forward
/// (step 1 → 2) enters from the right, back enters from the left.
class TwoStepSwitcher extends StatelessWidget {
  const TwoStepSwitcher({
    required this.step,
    required this.first,
    required this.second,
    super.key,
  });

  /// 0 shows [first], anything else shows [second].
  final int step;
  final Widget first;
  final Widget second;

  static const _secondKey = ValueKey(1);

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [...previous, ?current],
      ),
      transitionBuilder: (child, animation) => SlideTransition(
        position: Tween(
          begin: Offset(child.key == _secondKey ? 1 : -1, 0),
          end: Offset.zero,
        ).animate(animation),
        child: child,
      ),
      child: step == 0
          ? KeyedSubtree(key: const ValueKey(0), child: first)
          : KeyedSubtree(key: _secondKey, child: second),
    );
  }
}

/// Step-2 header: a back button and a one-line summary title.
class CategoryStepHeader extends StatelessWidget {
  const CategoryStepHeader({
    required this.title,
    required this.onBack,
    super.key,
  });

  final String title;

  /// Null disables the back button (e.g. while saving).
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back),
          onPressed: onBack,
        ),
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleMedium,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// The category grid sized for a sheet step, with loading and error states.
class CategoryStepGrid extends StatelessWidget {
  const CategoryStepGrid({
    required this.categories,
    required this.selectedId,
    required this.onSelected,
    required this.onAddNew,
    this.allowDeselect = false,
    super.key,
  });

  final AsyncValue<List<Category>> categories;
  final int? selectedId;
  final ValueChanged<int?> onSelected;
  final VoidCallback onAddNew;
  final bool allowDeselect;

  @override
  Widget build(BuildContext context) {
    final loaded = categories.value;
    return SizedBox(
      // Capped at 40% of the screen, but never so tall that the rest of the
      // step overflows on short screens.
      height: (MediaQuery.sizeOf(context).height * 0.4).clamp(120.0, 320.0),
      child: loaded != null
          ? BottomFade(
              child: CategoryGrid(
                categories: loaded,
                selectedId: selectedId,
                onSelected: onSelected,
                onAddNew: onAddNew,
                allowDeselect: allowDeselect,
              ),
            )
          : Center(
              child: categories.hasError
                  ? const Text('Could not load categories')
                  : const CircularProgressIndicator(),
            ),
    );
  }
}
