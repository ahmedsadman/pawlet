import 'package:flutter/material.dart';

import '../../../models/finance/category.dart';
import 'category_avatar.dart';

const double _avatarSize = 40;
// The selected ring sits outside the avatar (4px each side), so every cell
// reserves this much room to keep the grid still when selection changes.
const double _avatarSlot = _avatarSize + 8;
const double _labelSize = 11;

/// Four-column icon picker for step 2 of the add flow. Scrolls internally, so
/// the parent must bound its height.
///
/// Tapping the selected cell reports `null` only when [allowDeselect] is set;
/// otherwise it re-reports the same id.
class CategoryGrid extends StatelessWidget {
  const CategoryGrid({
    required this.categories,
    required this.selectedId,
    required this.onSelected,
    required this.onAddNew,
    this.allowDeselect = false,
    super.key,
  });

  final List<Category> categories;
  final int? selectedId;
  final ValueChanged<int?> onSelected;
  final VoidCallback onAddNew;
  final bool allowDeselect;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final labelHeight =
        MediaQuery.textScalerOf(context).scale(_labelSize) * 1.5;
    return GridView.builder(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
        mainAxisExtent: _avatarSlot + 4 + labelHeight,
      ),
      itemCount: categories.length + 1,
      itemBuilder: (context, i) {
        if (i == categories.length) {
          return _Cell(
            label: 'New',
            selected: false,
            onTap: onAddNew,
            avatar: Container(
              width: _avatarSize,
              height: _avatarSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: scheme.outline),
              ),
              child: Icon(
                Icons.add,
                size: _avatarSize * kCategoryIconRatio,
                color: scheme.onSurfaceVariant,
              ),
            ),
          );
        }
        final c = categories[i];
        final selected = c.id == selectedId;
        return _Cell(
          label: c.name,
          selected: selected,
          onTap: () => onSelected(selected && allowDeselect ? null : c.id),
          avatar: CategoryAvatar(
            iconKey: c.iconKey,
            color: Color(c.argb),
            size: _avatarSize,
            selected: selected,
          ),
        );
      },
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.avatar,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget avatar;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        children: [
          SizedBox(
            width: _avatarSlot,
            height: _avatarSlot,
            child: Center(child: avatar),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: scheme.onSurface,
              fontSize: _labelSize,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
