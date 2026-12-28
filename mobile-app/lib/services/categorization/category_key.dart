/// Version of the [categoryKey] algorithm. Bump it whenever the normalisation
/// changes, so keys stored under an older version are not matched against
/// keys produced by the new one.
const int kCategoryKeyVersion = 1;

const _months =
    'january|february|march|april|may|june|july|august|september|october|'
    'november|december|jan|feb|mar|apr|jun|jul|aug|sept|sep|oct|nov|dec';

// One optional separator between a month name and the digit it touches.
const _sep = r"[-/.'’ ]?";

final _urls = RegExp(r'https?://\S+|www\.\S+|\b[a-z0-9-]+\.[a-z]{2,}/\S*');
final _monthAfterDigit = RegExp('(?<=\\d)$_sep(?:$_months)(?![a-z])');
final _monthBeforeDigit = RegExp('(?<![a-z])(?:$_months)(?=$_sep\\d)');
final _clockSuffix = RegExp(
  r'(?<=\d)\s*(?:am|pm)(?![a-z])(?:\s*(?:bst|gmt|utc|ist)(?![a-z]))?',
);
final _word = RegExp(r'[\p{L}\p{M}\p{N}]+', unicode: true);
final _wordPart = RegExp(r'[\p{L}\p{M}]+|\p{N}+', unicode: true);
final _digit = RegExp(r'\p{N}', unicode: true);

/// Turns an SMS body into a key that stays the same across messages from the
/// same merchant, so a category the user picked once can be reused.
///
/// The text is lowercased, then URLs, month names that belong to a date and
/// am/pm (with a timezone tag) are removed. What remains is split into words
/// and every word containing a digit is dropped, which removes amounts, dates,
/// times, card and account numbers. Words are joined with single spaces.
/// Returns null when no words are left.
///
/// Example: "Purchase BDT 1,826.07 at SHOP on 29-Aug-26" -> "purchase bdt at
/// shop on".
String? categoryKey(String content) {
  final text = content
      .toLowerCase()
      .replaceAll(_urls, ' ')
      .replaceAll(_monthAfterDigit, ' ')
      .replaceAll(_monthBeforeDigit, ' ')
      .replaceAll(_clockSuffix, ' ');
  final words = <String>[];
  for (final word in _word.allMatches(text)) {
    for (final part in _wordPart.allMatches(word.group(0)!)) {
      final p = part.group(0)!;
      if (!_digit.hasMatch(p)) words.add(p);
    }
  }
  return words.isEmpty ? null : words.join(' ');
}
