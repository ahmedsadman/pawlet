/// One month's income/expense totals.
class SummaryBucket {
  const SummaryBucket({
    required this.monthStart,
    required this.income,
    required this.expense,
  });

  final DateTime monthStart;

  /// Decimal amounts kept as strings for precision.
  final String income;
  final String expense;

  double get incomeValue => double.tryParse(income) ?? 0;
  double get expenseValue => double.tryParse(expense) ?? 0;
}

/// Monthly income-vs-expense series backing the summary graph.
class Summary {
  const Summary({required this.series});

  final List<SummaryBucket> series;

  bool get isEmpty => series.isEmpty;
}
