import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/ui/widgets/finance/date_range_selector.dart';
import 'package:pawlet/utils/date_range.dart';

Future<List<DateRangePreset>> _pump(WidgetTester tester) async {
  final picked = <DateRangePreset>[];
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.theme,
      home: Scaffold(
        body: Center(
          child: DateRangeSelector(
            value: DateRangePreset.thisMonth,
            onSelected: picked.add,
          ),
        ),
      ),
    ),
  );
  return picked;
}

void main() {
  testWidgets('pill is 32dp tall visually', (tester) async {
    await _pump(tester);

    final surface = find
        .descendant(
          of: find.byType(OutlinedButton),
          matching: find.byType(Material),
        )
        .first;
    expect(tester.getSize(surface).height, 32);
  });

  testWidgets('pill meets the tap-target guideline', (tester) async {
    await _pump(tester);

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  });

  testWidgets('sheet lists each preset with its range', (tester) async {
    await _pump(tester);

    await tester.tap(find.byType(OutlinedButton));
    await tester.pumpAndSettle();

    for (final preset in DateRangePreset.values) {
      if (preset == DateRangePreset.allTime) continue;
      expect(
        find.text(formatDateRange(resolveDateRange(preset))!),
        findsWidgets,
        reason: preset.label,
      );
    }
    final allTime = tester.widget<ListTile>(
      find.widgetWithText(ListTile, 'All time'),
    );
    expect(allTime.subtitle, isNull);
  });

  testWidgets('picking a preset reports it', (tester) async {
    final picked = await _pump(tester);

    await tester.tap(find.byType(OutlinedButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Last 3 months'));
    await tester.pumpAndSettle();

    expect(picked, [DateRangePreset.last3Months]);
  });
}
