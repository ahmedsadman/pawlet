import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/models/finance/transaction.dart';

TransactionItem _tx({
  int? messageId,
  int? bankId,
  String? note,
  String? categoryName,
  bool categoryAuto = false,
}) => TransactionItem(
  id: 1,
  messageId: messageId,
  bankId: bankId,
  sender: 'BankSender',
  normalizedAmount: '10',
  normalizedCurrency: 'BDT',
  type: TxType.expense,
  date: DateTime(2026, 1, 1),
  note: note,
  categoryName: categoryName,
  categoryAuto: categoryAuto,
);

void main() {
  test('isAutoCategorized needs both the flag and a category', () {
    expect(
      _tx(categoryName: 'A', categoryAuto: true).isAutoCategorized,
      isTrue,
    );
    expect(_tx(categoryAuto: true).isAutoCategorized, isFalse);
    expect(_tx(categoryName: 'A').isAutoCategorized, isFalse);
  });

  test('an SMS row with a note is titled by the note', () {
    final tx = _tx(messageId: 1, bankId: 1, note: 'Rent');
    expect(tx.title, 'Rent');
    expect(tx.isTitledByNote, isTrue);
  });

  test('an SMS row without a note is titled by its sender', () {
    final tx = _tx(messageId: 1, bankId: 1);
    expect(tx.title, 'BankSender');
    expect(tx.isTitledByNote, isFalse);
  });

  test('a bank-less row with a cleared note falls back to its category, '
      'then Manual entry', () {
    expect(_tx(categoryName: 'Grocery').title, 'Grocery');
    expect(_tx().title, 'Manual entry');
    expect(_tx(note: 'Tea', categoryName: 'Grocery').title, 'Tea');
  });

  test('isTitledByNote is false for bank-less rows', () {
    expect(_tx(note: 'Tea').isTitledByNote, isFalse);
  });
}
