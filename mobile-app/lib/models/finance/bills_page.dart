import 'bill.dart';

/// A page of bills.
class BillsPage {
  const BillsPage({
    required this.bills,
    required this.total,
    required this.page,
    required this.pageSize,
  });

  final List<Bill> bills;
  final int total;
  final int page;
  final int pageSize;

  int get totalPages =>
      pageSize <= 0 ? 1 : (total / pageSize).ceil().clamp(1, 1 << 30);
}
