import 'package:flutter/material.dart';

import '../../../models/finance/category.dart';

/// Two-column category picker for step 2 of the add flow. Scrolls internally,
/// so the parent must bound its height.
class CategoryGrid extends StatelessWidget {
  const CategoryGrid({
    required this.categories,
    required this.selectedId,
    required this.onSelected,
    required this.onAddNew,
    super.key,
  });

  final List<Category> categories;
  final int? selectedId;
  final ValueChanged<int> onSelected;
  final VoidCallback onAddNew;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GridView.builder(
      shrinkWrap: false,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        mainAxisExtent: 48,
      ),
      itemCount: categories.length + 1,
      itemBuilder: (context, i) {
        if (i == categories.length) {
          return _Tile(
            label: '+ New category',
            color: scheme.onSurfaceVariant,
            showDot: false,
            selected: false,
            onTap: onAddNew,
          );
        }
        final c = categories[i];
        return _Tile(
          label: c.name,
          color: Color(c.argb),
          showDot: true,
          selected: c.id == selectedId,
          onTap: () => onSelected(c.id),
        );
      },
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.label,
    required this.color,
    required this.showDot,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool showDot;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: 0.16)
              : scheme.surfaceContainerHighest.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? color : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: Row(
          children: [
            if (showDot) ...[
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: showDot ? scheme.onSurface : color,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (selected)
              Text(
                '✓',
                style: TextStyle(color: color, fontWeight: FontWeight.w700),
              ),
          ],
        ),
      ),
    );
  }
}
