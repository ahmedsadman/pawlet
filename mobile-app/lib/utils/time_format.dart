// Date/time label helpers for the UI.
//
// The calendar-day labels ([dateLabel], [dateTimeLabel], [updatedLabel]) work
// in the phone's local time zone, with an injectable `now` for tests. "Today"
// and "Yesterday" are calendar days (since local midnight), not rolling 24-hour
// windows. A timestamp later than `now` (clock drift) is treated as `now`.

import 'dart:math';

const List<String> _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const List<String> _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// e.g. `Dec 1` (date range labels).
String monthDayLabel(DateTime d) => '${_months[d.month - 1]} ${d.day}';

/// e.g. `Oct 2026` (bill statement period).
String monthYearLabel(DateTime date) =>
    '${_months[date.month - 1]} ${date.year}';

/// e.g. `Oct '26` (compact chart axis label).
String monthYearShort(DateTime date) {
  final yy = (date.year % 100).toString().padLeft(2, '0');
  return "${_months[date.month - 1]} '$yy";
}

/// Resolves [time] and [now] to local wall-clock values, pulling a [time]
/// later than [now] back to [now].
(DateTime, DateTime) _resolve(DateTime time, DateTime? now) {
  final n = (now ?? DateTime.now()).toLocal();
  final t = time.toLocal();
  return (t.isAfter(n) ? n : t, n);
}

/// Whole calendar days from [time]'s date to [now]'s date (0 = same day).
/// Compared as UTC dates so a daylight-saving shift cannot skew the count.
int _calendarDaysBefore(DateTime time, DateTime now) => DateTime.utc(
  now.year,
  now.month,
  now.day,
).difference(DateTime.utc(time.year, time.month, time.day)).inDays;

/// 12-hour clock: `9:05 AM`, `12:00 AM` (midnight), `12:00 PM` (noon).
String clockLabel(DateTime time) {
  final hour12 = time.hour % 12 == 0 ? 12 : time.hour % 12;
  final period = time.hour < 12 ? 'AM' : 'PM';
  return '$hour12:${time.minute.toString().padLeft(2, '0')} $period';
}

/// Day part shared by [dateLabel] and [dateTimeLabel]. Both arguments must
/// already be resolved by [_resolve].
String _day(DateTime t, DateTime now) => switch (_calendarDaysBefore(t, now)) {
  0 => 'Today',
  1 => 'Yesterday',
  _ when t.year == now.year => '${t.day} ${_months[t.month - 1]}',
  _ => '${t.day} ${_months[t.month - 1]} ${t.year}',
};

/// Day-group header: `Today, Dec 25`, `Yesterday, Dec 24`,
/// `Wednesday, Dec 23`, and `Monday, Dec 15, 2025` (year only when it is not
/// the current one). Unlike the other labels it does not clamp a future time to
/// `now`: a future day shows its own weekday, so it never repeats "Today".
String dayHeaderLabel(DateTime time, {DateTime? now}) {
  final t = time.toLocal();
  final n = (now ?? DateTime.now()).toLocal();
  final md = monthDayLabel(t);
  return switch (_calendarDaysBefore(t, n)) {
    0 => 'Today, $md',
    1 => 'Yesterday, $md',
    _ when t.year == n.year => '${_weekdays[t.weekday - 1]}, $md',
    _ => '${_weekdays[t.weekday - 1]}, $md, ${t.year}',
  };
}

/// `Today`, `Yesterday`, `6 Oct`, or `14 Dec 2025` (year only when it is not
/// the current one).
String dateLabel(DateTime time, {DateTime? now}) {
  final (t, n) = _resolve(time, now);
  return _day(t, n);
}

/// [dateLabel] plus the time: `Today · 3:42 PM`, `Yesterday · 9:05 AM`,
/// `6 Oct · 3:42 PM`, `14 Dec 2025 · 3:42 PM`.
String dateTimeLabel(DateTime time, {DateTime? now}) {
  final (t, n) = _resolve(time, now);
  return '${_day(t, n)} · ${clockLabel(t)}';
}

/// Freshness label (the balance header prefixes it with "Updated"): relative
/// while still today (`just now` under a minute, then `5m ago`, then `2h ago`,
/// at most `23h ago`); from yesterday back it is identical to [dateTimeLabel].
String updatedLabel(DateTime time, {DateTime? now}) {
  final (t, n) = _resolve(time, now);
  if (_calendarDaysBefore(t, n) > 0) return dateTimeLabel(t, now: n);
  final elapsed = n.difference(t);
  if (elapsed.inMinutes < 1) return 'just now';
  if (elapsed.inHours < 1) return '${elapsed.inMinutes}m ago';
  // A same-day gap is under 24 h except on a 25-hour daylight-saving day.
  return '${min(elapsed.inHours, 23)}h ago';
}

/// Compact span between two events: `<1m`, `45m`, `2h 14m`, `3h`, `1d 3h`,
/// `4d`. Minutes are dropped once the span reaches a day.
String gapLabel(Duration gap) {
  final d = gap.abs();
  if (d.inMinutes < 1) return '<1m';
  if (d.inHours < 1) return '${d.inMinutes}m';
  if (d.inDays < 1) {
    final minutes = d.inMinutes % 60;
    return minutes == 0 ? '${d.inHours}h' : '${d.inHours}h ${minutes}m';
  }
  final hours = d.inHours % 24;
  return hours == 0 ? '${d.inDays}d' : '${d.inDays}d ${hours}h';
}
