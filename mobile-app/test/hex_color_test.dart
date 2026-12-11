import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/utils/hex_color.dart';

void main() {
  test('parses with and without #, any case', () {
    expect(parseHexArgb('A6DA95'), 0xFFA6DA95);
    expect(parseHexArgb('#a6da95'), 0xFFA6DA95);
    expect(parseHexArgb(' #A6dA95 '), 0xFFA6DA95);
  });

  test('rejects 3/7-digit and non-hex input', () {
    expect(parseHexArgb('abc'), isNull);
    expect(parseHexArgb('A6DA951'), isNull);
    expect(parseHexArgb('GGGGGG'), isNull);
    expect(parseHexArgb(''), isNull);
    expect(parseHexArgb('##A6DA95'), isNull);
  });

  test('formatHexRgb round-trips', () {
    expect(formatHexRgb(0xFFA6DA95), 'A6DA95');
    expect(formatHexRgb(0xFF000001), '000001');
    expect(parseHexArgb(formatHexRgb(0xFFEED49F)), 0xFFEED49F);
  });
}
