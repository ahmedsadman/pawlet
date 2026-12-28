import 'package:flutter/material.dart';

import '../../../utils/time_format.dart';
import 'filter_pill_style.dart';

/// Compact pill showing a transaction's day, shared by the add and edit
/// sheets. Tapping it opens a date picker (2000 up to today); the picked day
/// keeps [date]'s time of day so intra-day ordering stays stable.
///
/// A null [onChanged] makes it read-only: the button is disabled and greyed
/// out.
class DatePill extends StatelessWidget {
  const DatePill({required this.date, this.onChanged, super.key});

  final DateTime date;
  final ValueChanged<DateTime>? onChanged;

  Future<void> _pick(
    BuildContext context,
    ValueChanged<DateTime> onChanged,
  ) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      // A row dated after today (clock skew) would trip the picker's range
      // assert, so open on today instead.
      initialDate: date.isAfter(now) ? now : date,
      firstDate: DateTime(2000),
      lastDate: now,
    );
    if (picked == null) return;
    onChanged(
      // The full time of day, so re-picking the same day returns [date]
      // exactly and the edit sheet sees no change.
      DateTime(
        picked.year,
        picked.month,
        picked.day,
        date.hour,
        date.minute,
        date.second,
        date.millisecond,
        date.microsecond,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onChanged = this.onChanged;
    return OutlinedButton.icon(
      style: filterPillStyle(theme, foreground: theme.colorScheme.onSurface),
      onPressed: onChanged == null ? null : () => _pick(context, onChanged),
      icon: const Icon(Icons.calendar_today),
      label: Text(dateLabel(date)),
    );
  }
}
