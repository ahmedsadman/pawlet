import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/ui/widgets/finance/date_pill.dart';
import 'package:pawlet/utils/time_format.dart';

Future<List<DateTime>> _pump(
  WidgetTester tester,
  DateTime date, {
  bool readOnly = false,
}) async {
  final picked = <DateTime>[];
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.theme,
      home: Scaffold(
        body: Center(
          child: DatePill(date: date, onChanged: readOnly ? null : picked.add),
        ),
      ),
    ),
  );
  return picked;
}

void main() {
  final date = DateTime(2025, 3, 4, 15, 42);

  testWidgets('shows the day label', (tester) async {
    await _pump(tester, date);
    expect(find.text(dateLabel(date)), findsOneWidget);
    expect(find.byIcon(Icons.calendar_today), findsOneWidget);
  });

  testWidgets('picking a day keeps the time of day', (tester) async {
    final picked = await _pump(tester, date);
    await tester.tap(find.byType(DatePill));
    await tester.pumpAndSettle();
    await tester.tap(find.text('10'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(picked, [DateTime(2025, 3, 10, 15, 42)]);
  });

  testWidgets('re-picking the same day returns the exact date', (tester) async {
    final precise = DateTime(2025, 3, 4, 15, 42, 17, 345, 678);
    final picked = await _pump(tester, precise);
    await tester.tap(find.byType(DatePill));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(picked, [precise]);
  });

  testWidgets('cancel does not call onChanged', (tester) async {
    final picked = await _pump(tester, date);
    await tester.tap(find.byType(DatePill));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(picked, isEmpty);
  });

  testWidgets('null onChanged disables the pill', (tester) async {
    await _pump(tester, date, readOnly: true);
    final button = tester.widget<ButtonStyleButton>(
      find.descendant(
        of: find.byType(DatePill),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ),
    );
    expect(button.onPressed, isNull);
    await tester.tap(find.byType(DatePill), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsNothing);
    expect(find.byIcon(Icons.lock_outline), findsNothing);
    expect(find.byIcon(Icons.lock), findsNothing);
    expect(find.byIcon(Icons.calendar_today), findsOneWidget);
  });

  testWidgets('a date later than today still opens the picker', (tester) async {
    await _pump(tester, DateTime.now().add(const Duration(days: 2)));
    await tester.tap(find.byType(DatePill));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(DatePickerDialog), findsOneWidget);
  });
}
