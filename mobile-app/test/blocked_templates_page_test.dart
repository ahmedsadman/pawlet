import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/state/finance_providers.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/ui/settings/blocked_templates_page.dart';

import 'support/fake_category_blocks.dart';

Future<FakeCategoryBlocks> _pump(
  WidgetTester tester,
  FakeCategoryBlocks blocks,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [categoryBlocksProvider.overrideWithValue(blocks)],
      child: MaterialApp(
        theme: AppTheme.theme,
        home: const BlockedTemplatesPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return blocks;
}

void main() {
  final two = [
    blockedTemplate(
      'a',
      sender: 'TrustPay Bank',
      content: 'Dear Sir, debited by 9500.00 BDT.',
      messageDate: DateTime(2020, 9, 15),
    ),
    blockedTemplate(
      'b',
      sender: 'BRAC-BANK',
      content: 'Tk 15,000.00 has been transferred.',
      messageDate: DateTime(2020, 9, 2),
    ),
  ];

  testWidgets('lists blocked messages newest first with sender, date and '
      'full text', (tester) async {
    await _pump(tester, FakeCategoryBlocks(two));
    expect(find.textContaining('TrustPay Bank'), findsOneWidget);
    expect(find.textContaining('15 Sep 2020'), findsOneWidget);
    expect(find.textContaining('2 Sep 2020'), findsOneWidget);
    expect(find.text('Dear Sir, debited by 9500.00 BDT.'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Dear Sir, debited by 9500.00 BDT.')).dy,
      lessThan(
        tester.getTopLeft(find.text('Tk 15,000.00 has been transferred.')).dy,
      ),
    );
    expect(find.text('Unblock'), findsNWidgets(2));
    expect(find.textContaining('never categorized automatically'), findsOne);
  });

  testWidgets('Unblock removes the card and shows the snackbar', (
    tester,
  ) async {
    final blocks = await _pump(tester, FakeCategoryBlocks(two));
    await tester.tap(find.text('Unblock').first);
    await tester.pumpAndSettle();
    expect(blocks.rows.map((t) => t.key), ['b']);
    expect(find.text('Dear Sir, debited by 9500.00 BDT.'), findsNothing);
    expect(
      find.text(
        'Unblocked. Messages like this will be learned from your next pick.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Undo restores the block', (tester) async {
    final blocks = await _pump(tester, FakeCategoryBlocks(two));
    await tester.tap(find.text('Unblock').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(blocks.rows.map((t) => t.key), ['a', 'b']);
    expect(find.text('Dear Sir, debited by 9500.00 BDT.'), findsOneWidget);
  });

  testWidgets('empty state shows both lines', (tester) async {
    await _pump(tester, FakeCategoryBlocks());
    expect(find.text('No blocked templates.'), findsOneWidget);
    expect(
      find.text("Block one from a transaction's category step."),
      findsOneWidget,
    );
    expect(find.text('Unblock'), findsNothing);
  });
}
