// 3-month trend metrics.

/// Which way a metric moved over the recent window. `isNew` means the prior
/// baseline was empty or too thin to trust (rendered as a "New" chip). Good/bad
/// coloring is applied by the UI, not encoded here.
enum TrendDirection { up, down, flat, isNew }

/// An amount metric (income or spend): last-3-month average with a
/// recent-vs-prior badge and a 6-month sparkline.
class TrendMetric {
  const TrendMetric({
    required this.recentAvg,
    required this.priorAvg,
    required this.changePct,
    required this.direction,
    required this.spark,
  });

  /// Decimal amounts kept as strings for precision.
  final String recentAvg;
  final String priorAvg;

  /// Signed percent change, or null when there is no trustworthy baseline.
  final String? changePct;
  final TrendDirection direction;
  final List<String> spark;
}

/// Savings rate (fraction 0..1) with a percentage-point badge. `recent`/`prior`
/// and individual spark entries are null when that window/month had no income.
class SavingsRateTrend {
  const SavingsRateTrend({
    required this.recent,
    required this.prior,
    required this.changePp,
    required this.direction,
    required this.spark,
  });

  final String? recent;
  final String? prior;
  final String? changePp;
  final TrendDirection direction;
  final List<String?> spark;
}

/// The full trends payload backing the Trends card.
class Trends {
  const Trends({
    required this.windowMonths,
    required this.sparkMonths,
    required this.income,
    required this.spend,
    required this.savingsRate,
  });

  final int windowMonths;
  final List<DateTime> sparkMonths;
  final TrendMetric income;
  final TrendMetric spend;
  final SavingsRateTrend savingsRate;
}
