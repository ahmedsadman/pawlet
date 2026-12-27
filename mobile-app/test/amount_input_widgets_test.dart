import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/ui/widgets/finance/amount_display.dart';
import 'package:pawlet/ui/widgets/finance/amount_keypad.dart';
import 'package:pawlet/ui/widgets/finance/note_pill.dart';

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    theme: AppTheme.theme,
    home: Scaffold(body: child),
  ),
);

void _narrow(WidgetTester tester) {
  tester.view.physicalSize = const Size(320, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('keypad emits key ids', (tester) async {
    final keys = <String>[];
    await _pump(tester, AmountKeypad(onKey: keys.add));
    await tester.tap(find.byKey(const ValueKey('amount-key-7')));
    await tester.tap(find.byKey(const ValueKey('amount-key-*')));
    await tester.tap(find.byKey(const ValueKey('amount-key-back')));
    expect(keys, ['7', '*', 'back']);
  });

  testWidgets('display shows expression and live result in neutral text', (
    tester,
  ) async {
    await _pump(tester, const AmountDisplay(input: '60*2', currency: 'BDT'));
    expect(find.text('60 × 2'), findsOneWidget);
    expect(find.text('120'), findsOneWidget);
    final result = tester.widget<Text>(find.text('120'));
    expect(result.style?.color, AppTheme.theme.colorScheme.onSurface);
  });

  testWidgets('display shows the typed number without an expression line', (
    tester,
  ) async {
    await _pump(tester, const AmountDisplay(input: '60.', currency: 'BDT'));
    expect(find.text('60.'), findsOneWidget);
    expect(find.text('60 ×'), findsNothing);
  });

  testWidgets('display keeps its height when an operator appears', (
    tester,
  ) async {
    await _pump(tester, const AmountDisplay(input: '60', currency: 'BDT'));
    final before = tester.getSize(find.byType(AmountDisplay)).height;
    await _pump(tester, const AmountDisplay(input: '60+', currency: 'BDT'));
    expect(tester.getSize(find.byType(AmountDisplay)).height, before);
  });

  testWidgets('display shows a dash on division by zero', (tester) async {
    await _pump(tester, const AmountDisplay(input: '5/0', currency: 'BDT'));
    expect(find.text('—'), findsOneWidget);
  });

  testWidgets('display shows 0 when empty', (tester) async {
    await _pump(tester, const AmountDisplay(input: '', currency: 'BDT'));
    expect(find.text('0'), findsOneWidget);
  });

  testWidgets('display shows the hint and is tappable when given onTap', (
    tester,
  ) async {
    var taps = 0;
    await _pump(
      tester,
      AmountDisplay(
        input: '350',
        currency: 'BDT',
        hint: 'Tap to change amount',
        onTap: () => taps++,
      ),
    );
    await tester.tap(find.text('Tap to change amount'));
    expect(taps, 1);
  });

  testWidgets('a long input does not overflow', (tester) async {
    _narrow(tester);
    await _pump(tester, AmountDisplay(input: '9' * 24, currency: 'BDT'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('summary row shows expression and result and is tappable', (
    tester,
  ) async {
    var taps = 0;
    await _pump(
      tester,
      AmountSummaryRow(input: '60*2', currency: 'BDT', onTap: () => taps++),
    );
    expect(find.text('60 × 2'), findsOneWidget);
    expect(find.text('120'), findsOneWidget);
    await tester.tap(find.byType(AmountSummaryRow));
    expect(taps, 1);
  });

  testWidgets('a long input in the summary row does not overflow', (
    tester,
  ) async {
    _narrow(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await _pump(
      tester,
      AmountSummaryRow(input: '9' * 24, currency: 'BDT', onTap: () {}),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('note pill truncates a 100-char note on one line', (
    tester,
  ) async {
    _narrow(tester);
    final note = 'a' * 100;
    await _pump(
      tester,
      Row(
        children: [
          OutlinedButton(onPressed: () {}, child: const Text('Today')),
          Flexible(
            child: NotePill(note: note, onTap: () {}),
          ),
        ],
      ),
    );
    expect(tester.takeException(), isNull);
    final text = tester.widget<Text>(find.text(note));
    expect(text.maxLines, 1);
    expect(text.overflow, TextOverflow.ellipsis);
    expect(tester.getRect(find.byType(NotePill)).right, lessThanOrEqualTo(320));
  });

  testWidgets('an empty note pill says Add note', (tester) async {
    await _pump(tester, NotePill(note: '', onTap: () {}));
    expect(find.text('Add note'), findsOneWidget);
  });
}
