import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/models/finance/pairing_suggestion.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/ui/widgets/expand_reveal.dart';
import 'package:pawlet/ui/widgets/finance/pairing_card.dart';

import 'support/balance_test_overrides.dart';
import 'support/pairing_fakes.dart';

Future<List<bool>> _pump(
  WidgetTester tester,
  PairingSuggestion s, {
  bool hidden = false,
}) async {
  final answers = <bool>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [overrideBalanceHidden(hidden)],
      child: MaterialApp(
        theme: AppTheme.theme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: PairingCard(suggestion: s, onAnswer: answers.add),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return answers;
}

void main() {
  testWidgets('a transfer card shows both legs, gap and difference', (
    tester,
  ) async {
    await _pump(tester, transferSuggestion(1, 2, otherMatches: 1));

    expect(find.text('TRANSFER'), findsOneWidget);
    expect(find.text('Are these one internal transfer?'), findsOneWidget);
    expect(find.text('MTB'), findsOneWidget);
    expect(find.text('City Bank'), findsOneWidget);
    expect(find.text('−1,510.00 BDT'), findsOneWidget);
    expect(find.text('+1,500.00 BDT'), findsOneWidget);
    expect(find.text('2h apart · 10.00 BDT difference'), findsOneWidget);
    expect(find.text('1 more transaction also matches'), findsOneWidget);
  });

  testWidgets('a categorized leg shows its category icon and name', (
    tester,
  ) async {
    final base = transferSuggestion(1, 2);
    await _pump(
      tester,
      PairingSuggestion(
        kind: base.kind,
        from: pairingLeg(
          1,
          categoryName: 'Grocery',
          categoryArgb: 0xFF40A02B,
          categoryIcon: 'restaurant',
        ),
        to: base.to,
      ),
    );

    // Icon should be present
    expect(find.byType(Icon), findsWidgets);
    // Category name as text (not in a FinanceBadge pill)
    expect(find.text('Grocery'), findsOneWidget);
    // No FinanceBadge for the category
    expect(
      find.descendant(
        of: find.byType(Text),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Padding && widget.toString().contains('FinanceBadge'),
        ),
      ),
      findsNothing,
    );
    expect(find.text('Pairing removes the category.'), findsOneWidget);
  });

  testWidgets(
    'shows a category pill on a categorized leg and the removal note',
    (tester) async {
      final base = transferSuggestion(1, 2);
      await _pump(
        tester,
        PairingSuggestion(
          kind: base.kind,
          from: pairingLeg(
            1,
            categoryName: 'Grocery',
            categoryArgb: 0xFF40A02B,
            categoryIcon: 'restaurant',
          ),
          to: base.to,
        ),
      );

      expect(find.text('Grocery'), findsOneWidget);
      expect(find.text('Pairing removes the category.'), findsOneWidget);
    },
  );

  testWidgets('no removal note when neither leg is categorized', (
    tester,
  ) async {
    await _pump(tester, transferSuggestion(1, 2));

    expect(find.text('Pairing removes the category.'), findsNothing);
  });

  testWidgets('a card-payment card names the card', (tester) async {
    await _pump(tester, cardSuggestion(1, 2));

    expect(find.text('CARD'), findsOneWidget);
    expect(find.text('Did this pay your card?'), findsOneWidget);
    expect(find.text('EBL ••1234'), findsOneWidget);
    expect(find.text('1d 3h apart'), findsOneWidget);
    expect(find.textContaining('more'), findsNothing);
  });

  testWidgets('Yes and No report the answer', (tester) async {
    final answers = await _pump(tester, transferSuggestion(1, 2));

    await tester.tap(find.text('No'));
    await tester.tap(find.text('Yes, pair'));

    expect(answers, [false, true]);
  });

  testWidgets('Show messages reveals both backing texts', (tester) async {
    await _pump(
      tester,
      transferSuggestion(1, 2, fromMessage: 11, toMessage: 12),
    );

    await tester.tap(find.text('Show messages'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Body of message 11'), findsOneWidget);
    expect(find.text('Body of message 12'), findsOneWidget);
    expect(find.text('Hide messages'), findsOneWidget);
  });

  testWidgets('hidden balances leave the difference and messages visible', (
    tester,
  ) async {
    await _pump(
      tester,
      transferSuggestion(1, 2, fromMessage: 11, toMessage: 12),
      hidden: true,
    );

    expect(find.text('−1,510.00 BDT'), findsOneWidget);
    expect(find.textContaining('difference'), findsOneWidget);
    expect(find.text('Show messages'), findsOneWidget);
  });

  testWidgets('Show messages reveals through ExpandReveal', (tester) async {
    await _pump(
      tester,
      transferSuggestion(1, 2, fromMessage: 11, toMessage: 12),
    );
    await tester.tap(find.text('Show messages'));
    await tester.pumpAndSettle();
    expect(
      find.ancestor(
        of: find.text('Body of message 11'),
        matching: find.byType(ExpandReveal),
      ),
      findsOneWidget,
    );
  });
}
