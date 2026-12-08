/// Money helpers. All amounts are integer minor units (centavos).
library;

/// Parses a user-entered major-unit string ("12.34") into minor units.
/// Rounds half-up at the third decimal. Returns null when the input is not a
/// plain decimal number.
int? parseMajorToMinor(String input) {
  var text = input.trim().replaceAll(',', '');
  if (text.isEmpty) return null;
  final negative = text.startsWith('-');
  if (negative) text = text.substring(1);
  // A bare '-' (or '-.') is not a number.
  if (text.isEmpty || text == '.') return null;
  final parts = text.split('.');
  if (parts.length > 2) return null;
  final whole = parts[0].isEmpty ? '0' : parts[0];
  if (!RegExp(r'^\d+$').hasMatch(whole)) return null;
  final fraction = parts.length == 2 ? parts[1] : '';
  if (fraction.isNotEmpty && !RegExp(r'^\d+$').hasMatch(fraction)) return null;

  // BigInt parse so absurdly long inputs overflow-check reliably instead of
  // wrapping around int64 silently.
  final wholeValue = BigInt.tryParse(whole);
  if (wholeValue == null) return null;
  final padded = fraction.padRight(3, '0');
  final centsValue = int.tryParse(padded.substring(0, 2));
  if (centsValue == null) return null;
  var minor = wholeValue * BigInt.from(100) + BigInt.from(centsValue);
  if (padded.length > 2 && int.parse(padded[2]) >= 5) minor += BigInt.one;
  // Reject anything beyond exact double/integer safe range for centavos.
  if (minor > BigInt.from(9007199254740991)) return null;
  final value = minor.toInt();
  return negative ? -value : value;
}

/// Major-unit plain text for editable fields: 1234 -> "12.34".
String formatMinorPlain(int minor) {
  final negative = minor < 0;
  final abs = negative ? -minor : minor;
  final whole = abs ~/ 100;
  final cents = abs % 100;
  final text = cents == 0
      ? whole.toString()
      : '$whole.${cents.toString().padLeft(2, '0')}';
  return negative ? '-$text' : text;
}

/// Legacy double -> minor conversion, only for receiving old JSON backups.
int majorToMinor(num major) => (major * 100).round();

bool isFullPayment(int paid, int total) => paid == total;

int clampMinor(int value, int min, int max) => value.clamp(min, max);
