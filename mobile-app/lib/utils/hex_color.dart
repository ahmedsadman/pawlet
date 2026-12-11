final _hex6 = RegExp(r'^#?([0-9a-fA-F]{6})$');

/// Parses `RRGGBB` (optionally `#`-prefixed, any case) into an opaque ARGB
/// int, or null when [input] isn't exactly six hex digits.
int? parseHexArgb(String input) {
  final m = _hex6.firstMatch(input.trim());
  if (m == null) return null;
  return 0xFF000000 | int.parse(m.group(1)!, radix: 16);
}

/// Uppercase `RRGGBB` for [argb], without alpha or `#`.
String formatHexRgb(int argb) =>
    (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
