/// Finds a chassis number, a plate or a mileage in the text a photo was read
/// into. Pure text logic: no camera, no network, easy to test and to replace
/// with another reading service later.
library;

import 'vin.dart';

/// Letters a VIN may contain (no I, O or Q) and their weights for the check digit.
const _vinValues = {
  'A': 1, 'B': 2, 'C': 3, 'D': 4, 'E': 5, 'F': 6, 'G': 7, 'H': 8,
  'J': 1, 'K': 2, 'L': 3, 'M': 4, 'N': 5, 'P': 7, 'R': 9,
  'S': 2, 'T': 3, 'U': 4, 'V': 5, 'W': 6, 'X': 7, 'Y': 8, 'Z': 9,
};
const _vinWeights = [8, 7, 6, 5, 4, 3, 2, 10, 0, 9, 8, 7, 6, 5, 4, 3, 2];

/// True when the ninth character is the check digit the other sixteen call for
/// (the rule cars built for North America follow; many others happen to as well).
bool vinCheckDigitOk(String vin) {
  if (vin.length != 17) return false;
  var sum = 0;
  for (var i = 0; i < 17; i++) {
    final ch = vin[i];
    final value = int.tryParse(ch) ?? _vinValues[ch];
    if (value == null) return false;
    sum += value * _vinWeights[i];
  }
  final expected = sum % 11 == 10 ? 'X' : '${sum % 11}';
  return vin[8] == expected;
}

/// A reader often sees O, Q and I where a VIN can only have 0 and 1.
String _vinClean(String text) => text
    .toUpperCase()
    .replaceAll(RegExp(r'[\s\-_.:*]'), '')
    .replaceAll('O', '0')
    .replaceAll('Q', '0')
    .replaceAll('I', '1');

final _vinShape = RegExp(r'^[A-HJ-NPR-Z0-9]{17}$');

/// A real VIN has the right alphabet, letters as well as digits, and ends in a serial number.
bool _looksLikeVin(String text) =>
    _vinShape.hasMatch(text) && text.contains(RegExp('[A-Z]')) && RegExp(r'\d{4}$').hasMatch(text);

/// The 17-character chassis number in [lines], or null.
///
/// Every 17-character run that looks like a VIN is a candidate. The best one
/// wins: a fitting check digit counts most, then standing alone as a word (or
/// as a whole line), then starting with a known maker's code.
String? findVin(List<String> lines) {
  final scores = <String, int>{};
  void consider(String candidate, {required bool standsAlone}) {
    if (!_looksLikeVin(candidate)) return;
    final score = (vinCheckDigitOk(candidate) ? 4 : 0) + (standsAlone ? 2 : 0) + (decodeVin(candidate).brand != null ? 1 : 0);
    if (score > (scores[candidate] ?? -1)) scores[candidate] = score;
  }

  void scan(String text) {
    // The label in front of the number is not part of it.
    final line = text.toUpperCase().replaceAll(RegExp(r'\b(VIN|CHASSIS|FRAME)\b\s*(NO|NUMBER)?\.?\s*[:#]?'), ' ');
    for (final word in line.split(RegExp(r'\s+'))) {
      consider(_vinClean(word), standsAlone: true);
    }
    final joined = _vinClean(line);
    consider(joined, standsAlone: true);
    for (var i = 0; i + 17 <= joined.length; i++) {
      consider(joined.substring(i, i + 17), standsAlone: false);
    }
  }

  lines.forEach(scan);
  // A VIN is sometimes split over two lines of the sticker.
  for (var i = 0; i + 1 < lines.length; i++) {
    final joined = _vinClean(lines[i] + lines[i + 1]);
    consider(joined, standsAlone: true);
  }
  if (scores.isEmpty) return null;
  // The first candidate with the highest score (the map keeps the order they were found in).
  return scores.entries.reduce((best, next) => next.value > best.value ? next : best).key;
}

/// Words printed on UAE plates that are not part of the number.
final _plateNoise = RegExp(r'\b(DUBAI|ABU|DHABI|SHARJAH|AJMAN|FUJAIRAH|RAK|UAQ|UAE|U\.A\.E|A\.D|AD|DXB|SHJ)\b');

/// A UAE plate in the form the cards use: `<code>/<number>`, e.g. `A/52711`
/// (Dubai: a letter or two) or `11/12345` (Abu Dhabi: one or two digits).
/// Returns only the number when no code is visible, or null.
String? findPlate(List<String> lines) {
  final texts = lines
      .map((l) => l.toUpperCase().replaceAll(_plateNoise, ' ').replaceAll(RegExp(r'[^A-Z0-9 ]'), ' ').trim())
      .where((l) => l.isNotEmpty)
      .toList();

  String? number;
  String? code;

  // Code and number on the same line, in either order.
  for (final text in texts) {
    final codeFirst = RegExp(r'(?:^| )([A-Z]{1,2}|\d{1,2}) +(\d{3,5})(?: |$)').firstMatch(text);
    if (codeFirst != null) return '${codeFirst.group(1)}/${codeFirst.group(2)}';
    final numberFirst = RegExp(r'(?:^| )(\d{3,5}) +([A-Z]{1,2})(?: |$)').firstMatch(text);
    if (numberFirst != null) return '${numberFirst.group(2)}/${numberFirst.group(1)}';
    final glued = RegExp(r'^([A-Z]{1,2})(\d{3,5})$').firstMatch(text.replaceAll(' ', ''));
    if (glued != null) return '${glued.group(1)}/${glued.group(2)}';
  }

  // Otherwise the number and the code are separate pieces of text.
  for (final text in texts) {
    final compact = text.replaceAll(' ', '');
    if (number == null && RegExp(r'^\d{3,5}$').hasMatch(compact)) {
      number = compact;
    } else if (code == null && RegExp(r'^([A-Z]{1,2}|\d{1,2})$').hasMatch(compact)) {
      code = compact;
    }
  }
  if (number == null) return null;
  return code == null ? number : '$code/$number';
}

/// The odometer reading on a photo of the dashboard, in kilometres, or null.
///
/// A number next to "km" or "ODO" wins; otherwise the largest whole number of
/// four to seven digits. Times (12:45), decimals (trip meters) and numbers
/// next to "km/h" are ignored.
int? findMileage(List<String> lines) {
  int? labelled;
  final others = <int>[];
  for (final raw in lines) {
    final line = raw.toUpperCase();
    if (line.contains('KM/H') || line.contains('KMH') || line.contains('RPM') || line.contains('MPH')) continue;
    final text = line.replaceAll(RegExp(r'(?<=\d)[, ](?=\d{3}\b)'), ''); // 123,456 and 123 456
    for (final match in RegExp(r'(?<![\d.:])(\d{3,7})(?![\d.:])').allMatches(text)) {
      final value = int.parse(match.group(1)!);
      final digits = match.group(1)!.length;
      final nearLabel = RegExp(r'ODO|KM|كم').hasMatch(line);
      if (nearLabel && digits >= 3) {
        labelled = labelled == null || value > labelled ? value : labelled;
      } else if (digits >= 4) {
        others.add(value);
      }
    }
  }
  if (labelled != null) return labelled;
  if (others.isEmpty) return null;
  others.sort();
  return others.last;
}
