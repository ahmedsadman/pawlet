import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/ui/widgets/finance/effective_range_text.dart';
import 'package:pawlet/ui/widgets/finance/range_card.dart';
import 'package:pawlet/utils/date_range.dart';

Future<void> _pump(WidgetTester tester, DateRangePreset preset) =>
    tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: Scaffold(
          body: RangeCard(
            title: 'Spending Behavior',
            preset: preset,
            onSelected: (_) {},
            children: const [],
          ),
        ),
      ),
    );

void main() {
  testWidgets('shows the effective range under the title', (tester) async {
    await _pump(tester, DateRangePreset.thisMonth);

    final range = find.text(
      formatDateRange(resolveDateRange(DateRangePreset.thisMonth))!,
    );
    expect(range, findsOneWidget);
    expect(
      tester.getTopLeft(range).dy,
      greaterThanOrEqualTo(
        tester.getBottomLeft(find.text('Spending Behavior')).dy,
      ),
    );
  });

  testWidgets('all time shows no range line', (tester) async {
    await _pump(tester, DateRangePreset.allTime);

    expect(find.byType(EffectiveRangeText), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(EffectiveRangeText),
        matching: find.byType(Text),
      ),
      findsNothing,
    );
  });
}
