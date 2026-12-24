import 'package:decimal/decimal.dart';

import '../../theme/category_palette.dart';

/// Total spend for one category over a date range.
class CategorySpend {
  const CategorySpend({
    required this.categoryId,
    required this.name,
    required this.argb,
    required this.amount,
    this.iconKey = kFallbackCategoryIcon,
  });

  final int categoryId;
  final String name;

  /// Category color as a 32-bit ARGB value.
  final int argb;
  final Decimal amount;

  /// Catalogue key of the category's icon.
  final String iconKey;
}
