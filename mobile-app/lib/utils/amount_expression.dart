// Calculator input for transaction amounts: edits an expression one keypad key
// at a time and evaluates it exactly with `Decimal`.
//
// The input is kept with ASCII operators and no spaces (`60*2`); the format
// helpers turn it into display text (`60 × 2`).

import 'package:decimal/decimal.dart';

import 'currency_format.dart';

/// Key id of the keypad's backspace. The other ids are the characters they
/// insert: `0`–`9`, `.`, `+`, `-`, `*`, `/`.
const String kAmountKeyBackspace = 'back';

/// Longest input the keypad builds, so the display never has to fit more.
const int kMaxAmountInputLength = 24;

/// Results at or above this can't be saved: the rest of the app formats
/// amounts through `double`, which loses precision (and breaks formatting
/// from 1e21) for larger values.
final Decimal kMaxSavableAmount = Decimal.parse('1000000000000000');

/// Whether [value] can be saved as a transaction amount: positive and below
/// [kMaxSavableAmount].
bool isSavableAmount(Decimal? value) =>
    value != null && value > Decimal.zero && value < kMaxSavableAmount;

const _operators = {'+', '-', '*', '/'};
const _glyphs = {'+': '+', '-': '−', '*': '×', '/': '÷'};

bool _isOperator(String c) => _operators.contains(c);
bool _isDigit(String c) => c.length == 1 && '0123456789'.contains(c);

/// The number being typed at the end of [input] (after the last operator).
String _lastNumber(String input) {
  var i = input.length;
  while (i > 0 && !_isOperator(input[i - 1])) {
    i--;
  }
  return input.substring(i);
}

/// Returns [input] with [key] applied. When [replace] is true, a digit or `.`
/// starts a new input instead of extending [input] (Edit's first keypress);
/// operators and backspace work on [input] either way.
String applyAmountKey(String input, String key, {bool replace = false}) {
  if (key == kAmountKeyBackspace) {
    return input.isEmpty ? input : input.substring(0, input.length - 1);
  }
  if (replace && (_isDigit(key) || key == '.')) input = '';

  if (_isOperator(key)) {
    if (input.isEmpty) return input;
    if (_isOperator(input[input.length - 1])) {
      return input.substring(0, input.length - 1) + key;
    }
    return _capped(input, input + key);
  }

  final current = _lastNumber(input);
  if (key == '.') {
    if (current.contains('.')) return input;
    return _capped(input, input + (current.isEmpty ? '0.' : '.'));
  }
  if (_isDigit(key)) {
    if (current == '0') {
      return _capped(input, input.substring(0, input.length - 1) + key);
    }
    final dot = current.indexOf('.');
    if (dot >= 0 && current.length - dot - 1 >= 2) return input;
    return _capped(input, input + key);
  }
  return input;
}

String _capped(String old, String next) =>
    next.length > kMaxAmountInputLength ? old : next;

bool hasAmountOperator(String input) => input.split('').any(_isOperator);

/// Splits [input] into alternating number and operator tokens.
List<String> _tokens(String input) {
  final tokens = <String>[];
  final buffer = StringBuffer();
  for (final c in input.split('')) {
    if (_isOperator(c)) {
      tokens
        ..add(buffer.toString())
        ..add(c);
      buffer.clear();
    } else {
      buffer.write(c);
    }
  }
  if (buffer.isNotEmpty) tokens.add(buffer.toString());
  return tokens;
}

/// The value of [input], rounded to 2 places (half-up). A trailing operator is
/// ignored. Null for empty input or division by zero.
///
/// `×` and `÷` bind tighter than `+` and `−`. Each additive term keeps its
/// numerator and denominator separately, so division stays exact until the
/// term is converted (`100 ÷ 3 × 3` is exactly 100).
Decimal? evaluateAmount(String input) {
  var s = input;
  if (s.isNotEmpty && _isOperator(s[s.length - 1])) {
    s = s.substring(0, s.length - 1);
  }
  if (s.isEmpty) return null;
  final tokens = _tokens(s);
  // Keypad input never has an empty operand, but a stored amount such as
  // `-50` would; treat it as not computable rather than throwing.
  final numbers = [
    for (var i = 0; i < tokens.length; i += 2) Decimal.tryParse(tokens[i]),
  ];
  if (numbers.contains(null)) return null;

  var total = Decimal.zero;
  var sign = Decimal.one;
  var num = numbers[0]!;
  var den = Decimal.one;
  for (var i = 1; i < tokens.length; i += 2) {
    final op = tokens[i];
    final value = numbers[(i + 1) ~/ 2]!;
    switch (op) {
      case '*':
        num *= value;
      case '/':
        if (value == Decimal.zero) return null;
        den *= value;
      default:
        total += sign * (num / den).toDecimal(scaleOnInfinitePrecision: 10);
        sign = op == '-' ? -Decimal.one : Decimal.one;
        num = value;
        den = Decimal.one;
    }
  }
  total += sign * (num / den).toDecimal(scaleOnInfinitePrecision: 10);
  return total.round(scale: 2);
}

/// The string saved for [value]: plain, no separators, trailing zeros
/// trimmed (`120`, `120.5`).
String amountToStorage(Decimal value) => value.round(scale: 2).toString();

/// A stored amount as keypad input: rounded to 2 places with trailing zeros
/// trimmed (`350.00` -> `350`). Empty when [stored] is not a number or is
/// negative (a leading `-` would read as an operator).
String normalizeStoredAmount(String stored) {
  final value = Decimal.tryParse(stored.trim());
  return value == null || value < Decimal.zero ? '' : amountToStorage(value);
}

String _groupNumber(String number) {
  final dot = number.indexOf('.');
  if (dot < 0) return groupThousands(number);
  return '${groupThousands(number.substring(0, dot))}${number.substring(dot)}';
}

/// [input] for display: numbers grouped exactly as typed (a trailing `.` or
/// zeros stay visible), operators as spaced glyphs (`1,200 × 2`).
String formatAmountExpression(String input) {
  final parts = [
    for (final t in _tokens(input))
      _isOperator(t) ? _glyphs[t]! : _groupNumber(t),
  ];
  return parts.where((p) => p.isNotEmpty).join(' ');
}

/// [value] with two decimals and [currency], computed on the `Decimal` so huge
/// values format correctly: `1,234.50 BDT`.
String formatAmountMoney(Decimal value, String currency) {
  final negative = value < Decimal.zero;
  final fixed = value.abs().toStringAsFixed(2);
  return '${negative ? '-' : ''}${_groupNumber(fixed)} $currency';
}

/// [value] for display: grouped, with 2 decimals only when the fraction is
/// non-zero (`2,400`, `12.50`); negatives use a true minus sign (`−20`).
String formatAmountValue(Decimal value) {
  final negative = value < Decimal.zero;
  final abs = value.abs();
  final text = abs == abs.truncate()
      ? abs.truncate().toString()
      : abs.toStringAsFixed(2);
  return '${negative ? '−' : ''}${_groupNumber(text)}';
}
