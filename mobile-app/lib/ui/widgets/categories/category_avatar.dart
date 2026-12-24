import 'package:flutter/material.dart';

import '../../../theme/category_icons.dart';

/// Icon size as a fraction of a round category icon's diameter.
const double kCategoryIconRatio = 0.52;

/// A round category icon: tinted when idle, solid with a ring when [selected].
class CategoryAvatar extends StatelessWidget {
  const CategoryAvatar({
    required this.iconKey,
    required this.color,
    this.size = 40,
    this.selected = false,
    super.key,
  });

  final String? iconKey;
  final Color color;
  final double size;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    final avatar = Container(
      key: const ValueKey('category-avatar-fill'),
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? color : color.withValues(alpha: 0.18),
      ),
      child: Icon(
        categoryIcon(iconKey),
        size: size * kCategoryIconRatio,
        color: selected ? surface : color,
      ),
    );
    if (!selected) return avatar;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 2),
      ),
      child: avatar,
    );
  }
}
