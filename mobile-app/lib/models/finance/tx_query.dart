import 'transaction.dart';

/// Immutable transaction query: pagination, date window, type filter, and sort.
/// Value-equal so it can key a Riverpod family without churn.
class TxQuery {
  const TxQuery({
    this.page = 1,
    this.pageSize = 10,
    this.from,
    this.to,
    this.types = const [],
    this.sortBy = 'date',
    this.sortDir = 'desc',
  });

  final int page;
  final int pageSize;
  final DateTime? from;
  final DateTime? to;
  final List<TxType> types;

  /// `"date"` or `"amount"`.
  final String sortBy;

  /// `"asc"` or `"desc"`.
  final String sortDir;

  @override
  bool operator ==(Object other) =>
      other is TxQuery &&
      other.page == page &&
      other.pageSize == pageSize &&
      other.from == from &&
      other.to == to &&
      other.sortBy == sortBy &&
      other.sortDir == sortDir &&
      _sameTypes(other.types, types);

  @override
  int get hashCode => Object.hash(
    page,
    pageSize,
    from,
    to,
    sortBy,
    sortDir,
    Object.hashAll(types),
  );

  static bool _sameTypes(List<TxType> a, List<TxType> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
