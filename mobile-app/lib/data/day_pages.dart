/// Packs [days] (in display order, each with its row count) into pages of
/// whole days. A page closes once it holds at least [pageSize] rows, so a day
/// is never split; the last page may be shorter, and a day with more than
/// [pageSize] rows closes the page it lands on. Days with no rows are skipped.
List<List<DateTime>> packDayPages(List<(DateTime, int)> days, int pageSize) {
  final pages = <List<DateTime>>[];
  var current = <DateTime>[];
  var rows = 0;
  for (final (day, count) in days) {
    if (count <= 0) continue;
    current.add(day);
    rows += count;
    if (rows >= pageSize) {
      pages.add(current);
      current = <DateTime>[];
      rows = 0;
    }
  }
  if (current.isNotEmpty) pages.add(current);
  return pages;
}
