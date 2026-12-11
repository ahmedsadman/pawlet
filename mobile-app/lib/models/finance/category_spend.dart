import 'package:decimal/decimal.dart';

/// Total spend for one category over a date range.
class CategorySpend {
  const CategorySpend({
    required this.categoryId,
    required this.name,
    required this.argb,
    required this.amount,
  });

  final int categoryId;
  final String name;

  /// Category color as a 32-bit ARGB value.
  final int argb;
  final Decimal amount;
}
