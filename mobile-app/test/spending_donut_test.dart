import 'dart:math';

import 'package:decimal/decimal.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/models/finance/category_spend.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/ui/widgets/stats/spending_donut.dart';

CategorySpend _spend(int id, String name, String amount) => CategorySpend(
  categoryId: id,
  name: name,
  argb: 0xFFE53935,
  amount: Decimal.parse(amount),
  iconKey: 'restaurant',
);

Future<void> _pump(
  WidgetTester tester,
  List<CategorySpend> data, {
  int? selectedId,
}) => tester.pumpWidget(
  MaterialApp(
    theme: AppTheme.theme,
    home: Scaffold(
      body: Center(
        child: SpendingDonut(
          data: data,
          selectedId: selectedId,
          onSelect: (_) {},
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('growing from 2 to 3 slices does not throw', (tester) async {
    await _pump(tester, [_spend(1, 'A', '500'), _spend(2, 'B', '500')]);
    await _pump(tester, [
      _spend(1, 'A', '400'),
      _spend(2, 'B', '300'),
      _spend(3, 'C', '300'),
    ]);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('going from empty to 2 slices does not throw', (tester) async {
    await _pump(tester, const []);
    await _pump(tester, [_spend(1, 'A', '500'), _spend(2, 'B', '500')]);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('centre text stays inside the hole when a name is selected', (
    tester,
  ) async {
    final name = 'N' * 24;
    await _pump(tester, [
      _spend(1, name, '123456789'),
      _spend(2, 'B', '500'),
    ], selectedId: 1);
    await tester.pumpAndSettle();

    final r = tester
        .widget<PieChart>(find.byType(PieChart))
        .data
        .centerSpaceRadius;
    final box = tester.getSize(find.byKey(const ValueKey('donut-center')));
    final chord = 2 * sqrt(r * r - pow(box.height / 2, 2));
    expect(box.width, lessThanOrEqualTo(chord));
  });
}
