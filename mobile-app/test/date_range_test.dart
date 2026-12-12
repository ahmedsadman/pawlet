import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/utils/date_range.dart';

void main() {
  final now = DateTime(2025, 6, 15, 10, 30);

  test('all time resolves to an empty window', () {
    final range = resolveDateRange(DateRangePreset.allTime, now: now);
    expect(range.from, isNull);
    expect(range.to, isNull);
  });

  test('last 7 days spans from start-of-day 7 days ago to end of today', () {
    final range = resolveDateRange(DateRangePreset.last7Days, now: now);
    expect(range.from, DateTime(2025, 6, 8));
    expect(range.to, DateTime(2025, 6, 15, 23, 59, 59, 999));
  });

  test('this month starts at the first of the month', () {
    final range = resolveDateRange(DateRangePreset.thisMonth, now: now);
    expect(range.from, DateTime(2025, 6, 1));
    expect(range.to, DateTime(2025, 6, 15, 23, 59, 59, 999));
  });

  test('last month is a rolling 30-day window (matches web)', () {
    final range = resolveDateRange(DateRangePreset.lastMonth, now: now);
    expect(range.from, DateTime(2025, 5, 16));
    expect(range.to, DateTime(2025, 6, 15, 23, 59, 59, 999));
  });

  test('this year starts at the first day of the current year', () {
    final range = resolveDateRange(DateRangePreset.thisYear, now: now);
    expect(range.from, DateTime(2025, 1, 1));
    expect(range.to, DateTime(2025, 6, 15, 23, 59, 59, 999));
  });

  test('fromKey maps known keys and falls back otherwise', () {
    expect(DateRangePreset.fromKey('last_year'), DateRangePreset.lastYear);
    expect(DateRangePreset.fromKey(null), DateRangePreset.thisMonth);
    expect(DateRangePreset.fromKey('nonsense'), DateRangePreset.thisMonth);
  });

  test('DateRange is value-equal', () {
    final a = resolveDateRange(DateRangePreset.thisMonth, now: now);
    final b = resolveDateRange(DateRangePreset.thisMonth, now: now);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
  });

  group('coveringPreset', () {
    final n = DateTime(2026, 12, 2);

    test('keeps current when it covers', () {
      expect(
        coveringPreset(
          DateRangePreset.thisMonth,
          DateTime(2026, 12, 1),
          now: n,
        ),
        DateRangePreset.thisMonth,
      );
      expect(
        coveringPreset(DateRangePreset.allTime, DateTime(2020), now: n),
        DateRangePreset.allTime,
      );
    });

    test('picks last7Days at a month start', () {
      expect(
        coveringPreset(
          DateRangePreset.thisMonth,
          DateTime(2026, 11, 30),
          now: n,
        ),
        DateRangePreset.last7Days,
      );
    });

    test('escalates to last3Months then allTime', () {
      expect(
        coveringPreset(
          DateRangePreset.thisMonth,
          DateTime(2026, 10, 15),
          now: n,
        ),
        DateRangePreset.last3Months,
      );
      expect(
        coveringPreset(DateRangePreset.thisMonth, DateTime(2025, 1, 1), now: n),
        DateRangePreset.allTime,
      );
    });
  });

  group('formatDateRange', () {
    final now = DateTime(2026, 12, 12, 9);
    String? f(DateRangePreset p, DateTime n) =>
        formatDateRange(resolveDateRange(p, now: n), now: n);

    test('same-year range omits the year', () {
      expect(f(DateRangePreset.thisMonth, now), 'Dec 1 – Dec 12');
      expect(f(DateRangePreset.last3Months, now), 'Sep 13 – Dec 12');
    });

    test('range crossing a year shows the year on both ends', () {
      expect(f(DateRangePreset.lastYear, now), 'Dec 12, 2025 – Dec 12, 2026');
      final jan3 = DateTime(2026, 1, 3);
      expect(f(DateRangePreset.last7Days, jan3), 'Dec 27, 2025 – Jan 3, 2026');
    });

    test('all time has no label', () {
      expect(f(DateRangePreset.allTime, now), isNull);
    });
  });
}
