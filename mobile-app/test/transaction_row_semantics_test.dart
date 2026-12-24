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
}
