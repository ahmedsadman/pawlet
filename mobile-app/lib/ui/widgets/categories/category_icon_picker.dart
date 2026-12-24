import 'dart:math';

import 'package:flutter/material.dart';

import '../../../theme/category_icons.dart';
import 'category_avatar.dart';

const int _kIconsPerRow = 7;
const double _kIconCell = 36;

/// Grouped grid of category icons. Scrolls vertically on its own and builds
/// every cell eagerly.
class CategoryIconPicker extends StatelessWidget {
  const CategoryIconPicker({
    required this.selected,
    required this.color,
    required this.onSelected,
    super.key,
  });

  final String selected;
  final Color color;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final gap = max(
            0.0,
            (constraints.maxWidth - _kIconsPerRow * _kIconCell) /
                (_kIconsPerRow - 1),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (title, keys) in kCategoryIconGroups) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 8),
                  child: Text(
                    title.toUpperCase(),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
                for (var i = 0; i < keys.length; i += _kIconsPerRow)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        for (final (j, k)
                            in keys
                                .skip(i)
                                .take(_kIconsPerRow)
                                .toList()
                                .indexed) ...[
                          if (j > 0) SizedBox(width: gap),
                          _IconCell(
                            iconKey: k,
                            selected: k == selected,
                            color: color,
                            onTap: () => onSelected(k),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _IconCell extends StatelessWidget {
  const _IconCell({
    required this.iconKey,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final String iconKey;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: iconKey,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          key: ValueKey('icon-$iconKey'),
          width: _kIconCell,
          height: _kIconCell,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? color : scheme.surfaceContainerHighest,
          ),
          child: Icon(
            categoryIcon(iconKey),
            size: _kIconCell * kCategoryIconRatio,
            color: selected ? scheme.surface : scheme.onSurface,
          ),
        ),
      ),
    );
  }
}
