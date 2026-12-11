/// A user-defined expense category.
class Category {
  const Category({
    required this.id,
    required this.name,
    required this.argb,
    required this.sortOrder,
  });

  final int id;
  final String name;

  /// Color as a 32-bit ARGB value.
  final int argb;
  final int sortOrder;

  @override
  bool operator ==(Object other) =>
      other is Category &&
      other.id == id &&
      other.name == name &&
      other.argb == argb &&
      other.sortOrder == sortOrder;

  @override
  int get hashCode => Object.hash(id, name, argb, sortOrder);
}
