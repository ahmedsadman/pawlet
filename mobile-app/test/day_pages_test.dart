import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/data/day_pages.dart';

void main() {
  final d1 = DateTime(2026, 12, 1);
  final d2 = DateTime(2026, 12, 2);
  final d3 = DateTime(2026, 12, 3);
  final d4 = DateTime(2026, 12, 4);

  test('fills a page with whole days until it reaches pageSize', () {
    expect(packDayPages([(d1, 4), (d2, 4), (d3, 4), (d4, 2)], 10), [
      [d1, d2, d3],
      [d4],
    ]);
  });

  test('exactly pageSize closes the page', () {
    expect(packDayPages([(d1, 10), (d2, 1)], 10), [
      [d1],
      [d2],
    ]);
  });

  test('a big day closes the page it lands on', () {
    expect(packDayPages([(d1, 3), (d2, 25), (d3, 1)], 10), [
      [d1, d2],
      [d3],
    ]);
    expect(packDayPages([(d1, 25), (d2, 1)], 10), [
      [d1],
      [d2],
    ]);
  });

  test('skips zero-row days', () {
    expect(packDayPages([(d1, 0), (d2, 2), (d3, 0)], 10), [
      [d2],
    ]);
  });

  test('empty input gives no pages', () {
    expect(packDayPages([], 10), isEmpty);
  });
}
