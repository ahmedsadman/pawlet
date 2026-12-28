import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/models/finance/transaction.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/ui/widgets/finance/transaction_row.dart';

Future<void> _pump(WidgetTester tester, TransactionItem tx) =>
    tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: Scaffold(
          body: TransactionRow(
            tx: tx,
            currency: 'BDT',
            expanded: false,
            onTap: () {},
          ),
        ),
      ),
    );

void main() {
  testWidgets('categorized manual transfer row announces its details', (
    tester,
  ) async {
    await _pump(
      tester,
      TransactionItem(
        id: 1,
        messageId: null,
        sender: '',
        normalizedAmount: '30.00',
        normalizedCurrency: 'BDT',
        type: TxType.transfer,
        date: DateTime(2026, 1, 1),
        categoryId: 5,
        categoryName: 'Food',
        categoryArgb: 0xFFE64A19,
      ),
    );
    expect(find.bySemanticsLabel(RegExp('Food.*transfer')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Manual entry')), findsOneWidget);
  });

  testWidgets('uncategorized credit row with a bill announces its source', (
    tester,
  ) async {
    await _pump(
      tester,
      TransactionItem(
        id: 2,
        messageId: 7,
        bankAccountType: 'credit',
        sender: 'BANK',
        normalizedAmount: '30.00',
        normalizedCurrency: 'BDT',
        type: TxType.expense,
        date: DateTime(2026, 1, 1),
        billId: 3,
      ),
    );
    expect(find.bySemanticsLabel(RegExp('Credit card')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Linked to a bill')), findsOneWidget);
  });

  TransactionItem row({bool auto = false, String? type}) => TransactionItem(
    id: 3,
    messageId: 7,
    bankAccountType: type,
    sender: 'BANK',
    normalizedAmount: '30.00',
    normalizedCurrency: 'BDT',
    type: TxType.expense,
    date: DateTime(2026, 1, 1),
    categoryId: 5,
    categoryName: 'Food',
    categoryArgb: 0xFFE64A19,
    categoryAuto: auto,
  );

  testWidgets('an auto-categorized row shows the sparkle on line two', (
    tester,
  ) async {
    await _pump(tester, row(auto: true));
    expect(find.byIcon(Icons.auto_awesome), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('Categorized automatically')),
      findsOneWidget,
    );
  });

  testWidgets('a user-categorized row shows no sparkle', (tester) async {
    await _pump(tester, row());
    expect(find.byIcon(Icons.auto_awesome), findsNothing);
  });

  testWidgets('the sparkle follows the card icon', (tester) async {
    await _pump(tester, row(auto: true, type: 'credit'));
    final card = tester.getTopLeft(find.byIcon(Icons.credit_card_outlined));
    final spark = tester.getTopLeft(find.byIcon(Icons.auto_awesome));
    expect(card.dx, lessThan(spark.dx));
  });
}
