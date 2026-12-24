import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/ui/widgets/finance/day_header.dart';

Future<void> _pump(WidgetTester tester, {String? net}) => tester.pumpWidget(
  MaterialApp(
    theme: AppTheme.theme,
    home: Scaffold(
      body: DayHeader(day: DateTime(2020, 3, 4), net: net, currency: 'BDT'),
    ),
  ),
);

void main() {
  testWidgets('negative net shows a down arrow and no minus sign', (
    tester,
  ) async {
    await _pump(tester, net: '-8910.31');

    expect(find.byIcon(Icons.south_east), findsOneWidget);
    expect(find.textContaining('8,910.31', findRichText: true), findsOneWidget);
    expect(find.textContaining('−', findRichText: true), findsNothing);
    expect(find.textContaining('-', findRichText: true), findsNothing);
  });

  testWidgets('positive net shows an up arrow', (tester) async {
    await _pump(tester, net: '1200');

    expect(find.byIcon(Icons.north_east), findsOneWidget);
    expect(find.textContaining('1,200.00', findRichText: true), findsOneWidget);
  });

  testWidgets('no net shows only the label', (tester) async {
    await _pump(tester);

    expect(find.text('Wednesday, Mar 4, 2020'), findsOneWidget);
    expect(find.byType(Icon), findsNothing);
    expect(find.textContaining('BDT', findRichText: true), findsNothing);
  });

  testWidgets('net is announced with its direction', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, net: '-8910.31');
    expect(find.bySemanticsLabel('Net spent 8,910.31 BDT'), findsOneWidget);

    await _pump(tester, net: '184227');
    expect(find.bySemanticsLabel('Net earned 184,227.00 BDT'), findsOneWidget);
    handle.dispose();
  });
}
