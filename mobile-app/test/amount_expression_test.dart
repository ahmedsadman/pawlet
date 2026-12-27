import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/utils/amount_expression.dart';

/// Applies [keys] one by one; `<` stands for backspace. With [replaceFirst]
/// the first key is applied in replace mode (Edit's first keypress).
String type(String keys, {String from = '', bool replaceFirst = false}) {
  var s = from;
  for (var i = 0; i < keys.length; i++) {
    final k = keys[i] == '<' ? kAmountKeyBackspace : keys[i];
    s = applyAmountKey(s, k, replace: replaceFirst && i == 0);
  }
  return s;
}

Decimal d(String s) => Decimal.parse(s);

void main() {
  group('applyAmountKey', () {
    test('ignores an operator as the first key', () {
      expect(type('+'), '');
      expect(type('*5'), '5');
    });

    test('an operator right after another replaces it', () {
      expect(type('60+*'), '60*');
    });

    test('a leading dot becomes 0.', () {
      expect(type('.5'), '0.5');
      expect(type('5+.5'), '5+0.5');
    });

    test('allows one dot and two decimals per number', () {
      expect(type('1.2.3'), '1.23');
      expect(type('1.234'), '1.23');
      expect(type('1.23+4.567'), '1.23+4.56');
    });

    test('replaces a leading zero', () {
      expect(type('05'), '5');
      expect(type('5+05'), '5+5');
      expect(type('0.05'), '0.05');
    });

    test('backspace removes the last character', () {
      expect(type('60*2<<'), '60');
      expect(type('<'), '');
    });

    test('caps the input length', () {
      expect(type('9' * 30).length, kMaxAmountInputLength);
    });
  });

  group('applyAmountKey in replace mode', () {
    test('a digit or dot replaces the input', () {
      expect(type('4', from: '350', replaceFirst: true), '4');
      expect(type('.', from: '350', replaceFirst: true), '0.');
    });

    test('an operator continues from the input', () {
      expect(type('+4', from: '350', replaceFirst: true), '350+4');
    });

    test('backspace edits the input', () {
      expect(type('<', from: '350', replaceFirst: true), '35');
    });
  });

  group('evaluateAmount', () {
    test('is null for empty input', () {
      expect(evaluateAmount(''), isNull);
    });

    test('evaluates with precedence', () {
      expect(evaluateAmount('60*2'), d('120'));
      expect(evaluateAmount('60+10*2'), d('80'));
      expect(evaluateAmount('8-2/4'), d('7.5'));
    });

    test('ignores a trailing operator', () {
      expect(evaluateAmount('60*'), d('60'));
    });

    test('keeps division exact until the final rounding', () {
      expect(evaluateAmount('100/3*3'), d('100'));
      expect(evaluateAmount('10/3'), d('3.33'));
      expect(evaluateAmount('2/3'), d('0.67'));
    });

    test('adds decimals exactly', () {
      expect(evaluateAmount('0.1+0.2'), d('0.3'));
    });

    test('can go negative', () {
      expect(evaluateAmount('5-25'), d('-20'));
    });

    test('is null on division by zero', () {
      expect(evaluateAmount('5/0'), isNull);
      expect(evaluateAmount('5/0+1'), isNull);
    });

    test('accepts a trailing dot', () {
      expect(evaluateAmount('60.'), d('60'));
    });

    test('is null instead of throwing for a leading minus', () {
      expect(evaluateAmount('-50'), isNull);
    });
  });

  group('formatting', () {
    test('amountToStorage trims trailing zeros', () {
      expect(amountToStorage(d('120.50')), '120.5');
      expect(amountToStorage(d('120')), '120');
    });

    test('normalizeStoredAmount rounds to two places', () {
      expect(normalizeStoredAmount('350.00'), '350');
      expect(normalizeStoredAmount('1234.567'), '1234.57');
      expect(normalizeStoredAmount('abc'), '');
      expect(normalizeStoredAmount('-50'), '');
    });

    test('formatAmountExpression groups numbers as typed', () {
      expect(formatAmountExpression('1200*2'), '1,200 × 2');
      expect(formatAmountExpression('60*'), '60 ×');
      expect(formatAmountExpression('60.'), '60.');
      expect(formatAmountExpression('12.50'), '12.50');
      expect(formatAmountExpression('8-2/4'), '8 − 2 ÷ 4');
      expect(formatAmountExpression('1+1'), '1 + 1');
    });

    test('formatAmountValue groups and shows decimals only when non-zero', () {
      expect(formatAmountValue(d('2400')), '2,400');
      expect(formatAmountValue(d('12.5')), '12.50');
      expect(formatAmountValue(d('-20')), '−20');
      expect(formatAmountValue(d('1234567.8')), '1,234,567.80');
    });

    test('formatAmountMoney uses two decimals and the currency', () {
      expect(formatAmountMoney(d('120'), 'BDT'), '120.00 BDT');
      expect(
        formatAmountMoney(d('999999999999999999999999'), 'BDT'),
        '999,999,999,999,999,999,999,999.00 BDT',
      );
    });

    test('isSavableAmount needs a positive result below the cap', () {
      expect(isSavableAmount(d('0.01')), isTrue);
      expect(isSavableAmount(d('0')), isFalse);
      expect(isSavableAmount(d('-1')), isFalse);
      expect(isSavableAmount(null), isFalse);
      expect(isSavableAmount(kMaxSavableAmount), isFalse);
    });

    test('hasAmountOperator', () {
      expect(hasAmountOperator('60'), isFalse);
      expect(hasAmountOperator('60*'), isTrue);
    });
  });
}
