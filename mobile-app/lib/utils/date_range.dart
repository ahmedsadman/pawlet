import 'time_format.dart';

/// Date-range presets for the finance graph and transaction filters. Semantics
/// mirror the web frontend's `resolveDateRange` (rolling day windows).
enum DateRangePreset {
  last7Days('last_7_days', 'Last 7 days'),
  thisMonth('this_month', 'This month'),
  lastMonth('last_month', 'Last month'),
  last3Months('last_3_months', 'Last 3 months'),
  lastYear('last_year', 'Last year'),
  thisYear('this_year', 'This Year'),
  allTime('all_time', 'All time');

  const DateRangePreset(this.key, this.label);

  final String key;
  final String label;

  static DateRangePreset fromKey(
    String? key, {
    DateRangePreset fallback = DateRangePreset.thisMonth,
  }) => values.firstWhere((p) => p.key == key, orElse: () => fallback);
}

/// A resolved [from, to] window. Both null means "all time" (no filtering).
/// Value-equal so it can key a Riverpod family without churn.
class DateRange {
  const DateRange({this.from, this.to});

  final DateTime? from;
  final DateTime? to;

  @override
  bool operator ==(Object other) =>
      other is DateRange && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);
}

/// Local midnight of [d]'s calendar day (the key for per-day grouping).
DateTime startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime _endOfDay(DateTime d) =>
    DateTime(d.year, d.month, d.day, 23, 59, 59, 999);

DateRange _fromDays(DateTime now, int days) => DateRange(
  from: startOfDay(now.subtract(Duration(days: days))),
  to: _endOfDay(now),
);

/// Resolves a preset to a concrete window. [now] is injectable for tests.
DateRange resolveDateRange(DateRangePreset preset, {DateTime? now}) {
  final n = now ?? DateTime.now();
  switch (preset) {
    case DateRangePreset.allTime:
      return const DateRange();
    case DateRangePreset.last7Days:
      return _fromDays(n, 7);
    case DateRangePreset.thisMonth:
      return DateRange(from: DateTime(n.year, n.month, 1), to: _endOfDay(n));
    case DateRangePreset.lastMonth:
      return _fromDays(n, 30);
    case DateRangePreset.last3Months:
      return _fromDays(n, 90);
    case DateRangePreset.lastYear:
      return _fromDays(n, 365);
    case DateRangePreset.thisYear:
      return DateRange(from: DateTime(n.year), to: _endOfDay(n));
  }
}

/// Short label for a resolved window, e.g. `Dec 1 – Dec 12`. Both ends get
/// the year (`Dec 12, 2025 – Dec 12, 2026`) when either falls outside the
/// current year. Null for "all time" (no bounds). [now] is injectable for tests.
String? formatDateRange(DateRange range, {DateTime? now}) {
  final from = range.from;
  final to = range.to;
  if (from == null || to == null) return null;
  final year = (now ?? DateTime.now()).year;
  final withYear = from.year != year || to.year != year;
  String label(DateTime d) =>
      withYear ? '${monthDayLabel(d)}, ${d.year}' : monthDayLabel(d);
  return '${label(from)} – ${label(to)}';
}

bool _covers(DateRange r, DateTime d) =>
    (r.from == null || !d.isBefore(r.from!)) &&
    (r.to == null || !d.isAfter(r.to!));

/// [current] if its window contains [oldest]; otherwise the narrowest of
/// last 7 days / this month / last 3 months / all time that does.
DateRangePreset coveringPreset(
  DateRangePreset current,
  DateTime oldest, {
  DateTime? now,
}) {
  if (_covers(resolveDateRange(current, now: now), oldest)) return current;
  const candidates = [
    DateRangePreset.last7Days,
    DateRangePreset.thisMonth,
    DateRangePreset.last3Months,
    DateRangePreset.allTime,
  ];
  return candidates.firstWhere(
    (p) => _covers(resolveDateRange(p, now: now), oldest),
    orElse: () => DateRangePreset.allTime,
  );
}
