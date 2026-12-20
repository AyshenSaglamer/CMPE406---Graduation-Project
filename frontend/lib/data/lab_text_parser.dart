/// Reads lab values out of the text of a lab report (from the phone's text
/// recognition of a photo, or the text of a PDF). Only a suggestion: the
/// patient checks every value before it is saved.
///
/// The report is read line by line. A line that names a known test (Turkish
/// or English, e.g. "HbA1c", "Açlık kan şekeri", "LDL Kolesterol") gives the
/// first number after the name as the value; a reference range such as
/// "70-100" is skipped. Values in another unit are converted to the unit of
/// the backend's catalogue (mmol/L glucose -> mg/dL ...); a value in a unit
/// that cannot be converted, or outside a plausible range, is left out
/// rather than suggested wrong. Each test is taken once (the first line).
library;

/// A value found in the report, in the catalogue's unit.
class LabReading {
  const LabReading({
    required this.code,
    required this.value,
    required this.line,
  });

  /// Catalogue code, e.g. "HBA1C".
  final String code;
  final double value;

  /// The report line it was read from (shown to the patient to check).
  final String line;

  @override
  String toString() => 'LabReading($code, $value)';
}

/// What a report gave: its values and, if found, when the samples were taken.
class ParsedLabReport {
  const ParsedLabReport({required this.readings, this.takenOn});

  final List<LabReading> readings;
  final DateTime? takenOn;
}

class _Test {
  const _Test(
    this.code,
    this.pattern, {
    required this.unit,
    required this.min,
    required this.max,
    this.convert = const {},
    this.alsoAccepted = const [],
    this.unless,
  });

  final String code;

  /// Matched against the normalised line (see [normaliseLabText]).
  final RegExp pattern;

  /// The catalogue's unit, normalised.
  final String unit;

  /// Plausible values in [unit]; anything else is a misread.
  final double min;
  final double max;

  /// Other units (normalised) and how to turn their values into [unit].
  final Map<String, double Function(double)> convert;

  /// Other spellings of [unit] (normalised) that need no conversion.
  final List<String> alsoAccepted;

  /// A line matching this is not this test (e.g. "idrar" for blood glucose).
  final RegExp? unless;
}

/// Patterns run on a line split into its cells, one per line (see
/// [parseLabReport]), so `^` is the start of a cell.
RegExp _re(String pattern) => RegExp(pattern, multiLine: true);

double _round(double value, int decimals) =>
    double.parse(value.toStringAsFixed(decimals));

/// In priority order: a line is given to the first test that matches it
/// (HbA1c before the glucose tests, LDL / HDL before total cholesterol,
/// the urine tests before the blood ones ...).
final List<_Test> _tests = [
  _Test(
    'HBA1C',
    _re(r'hb\s*a\s*[1il]\s*c|ha?emoglobin\s*a\s*[1il]\s*c|glik(oz)?(ile|e)\s*hemoglobin|glycated\s*ha?emoglobin'),
    unit: '%',
    min: 3,
    max: 20,
    convert: {'mmol/mol': (v) => _round(v / 10.929 + 2.15, 1)},
  ),
  _Test(
    'UACR',
    _re(r'(mikro)?albumin\s*/\s*kreatinin|albumin\s*creatinine|\buacr\b|\bacr\b'),
    unit: 'mg/g',
    min: 0,
    max: 5000,
  ),
  _Test(
    'URINE_GLUCOSE',
    _re(r'idrar(da)?\s*(glukoz|seker)|urine\s*glucose'),
    unit: 'mg/dl',
    min: 0,
    max: 5000,
  ),
  _Test(
    'URINE_KETONE',
    _re(r'idrar(da)?\s*keton|urine\s*ketones?'),
    unit: 'mg/dl',
    min: 0,
    max: 500,
  ),
  _Test(
    'BLOOD_KETONE',
    _re(r'kan\s*keton|beta\s*-?\s*hidroksi|hidroksibutirat|blood\s*ketones?'),
    unit: 'mmol/l',
    min: 0,
    max: 15,
  ),
  _Test(
    'POSTPRANDIAL_GLUCOSE_2H',
    _re(r'tokluk\s*(kan\s*)?(sekeri|glukozu?)|postprandial|\btks\b|ogtt\s*2|2\.?\s*saat'),
    unit: 'mg/dl',
    min: 20,
    max: 900,
    convert: {'mmol/l': (v) => _round(v * 18.016, 0)},
  ),
  _Test(
    'FASTING_GLUCOSE',
    _re(r'ac[il]{0,2}k\s*(kan\s*)?(sekeri|glukozu?)|\bkan\s*sekeri|fasting\s*(plasma\s*)?glucose|\baks\b|\bglukoz\b|\bglucose\b|\bglikoz\b'),
    unit: 'mg/dl',
    min: 20,
    max: 700,
    convert: {'mmol/l': (v) => _round(v * 18.016, 0)},
    unless: _re(r'idrar|urine'),
  ),
  _Test(
    'LDL',
    _re(r'\bldl\b'),
    unit: 'mg/dl',
    min: 5,
    max: 500,
    convert: {'mmol/l': (v) => _round(v * 38.67, 0)},
  ),
  _Test(
    'HDL',
    _re(r'\bhdl\b'),
    unit: 'mg/dl',
    min: 5,
    max: 200,
    convert: {'mmol/l': (v) => _round(v * 38.67, 0)},
    unless: _re(r'non\s*-?\s*hdl'),
  ),
  _Test(
    'TRIGLYCERIDES',
    _re(r'trigliseri[dt]|triglycerides?'),
    unit: 'mg/dl',
    min: 10,
    max: 5000,
    convert: {'mmol/l': (v) => _round(v * 88.57, 0)},
  ),
  _Test(
    'TOTAL_CHOLESTEROL',
    _re(r'total\s*kolesterol|kolesterol\s*\(?\s*total|total\s*cholesterol|^\s*kolesterol\b|^\s*cholesterol\b'),
    unit: 'mg/dl',
    min: 50,
    max: 1000,
    convert: {'mmol/l': (v) => _round(v * 38.67, 0)},
    unless: _re(r'ldl|hdl'),
  ),
  _Test(
    'EGFR',
    _re(r'\be\s*-?\s*gfr\b|\bgfr\b'),
    unit: 'ml/min/1.73m2',
    min: 1,
    max: 200,
    alsoAccepted: ['ml/min', 'ml/dk', 'ml/dk/1.73m2', 'ml/dak/1.73m2', 'ml/dak'],
  ),
  _Test(
    'CREATININE',
    _re(r'kreatinin|creatinine'),
    unit: 'mg/dl',
    min: 0.1,
    max: 20,
    convert: {'umol/l': (v) => _round(v / 88.4, 2)},
    unless: _re(r'klirens|clearance'),
  ),
  _Test(
    'ALT',
    _re(r'\balt\b|\bsgpt\b|alanin\s*aminotransferaz'),
    unit: 'u/l',
    min: 1,
    max: 5000,
    alsoAccepted: ['iu/l'],
  ),
  _Test(
    'AST',
    _re(r'\bast\b|\bsgot\b|aspartat\s*aminotransferaz'),
    unit: 'u/l',
    min: 1,
    max: 5000,
    alsoAccepted: ['iu/l'],
  ),
  _Test(
    'SODIUM',
    _re(r'sodyum|sodium|^\s*na\b'),
    unit: 'mmol/l',
    min: 100,
    max: 180,
    alsoAccepted: ['meq/l'],
  ),
  _Test(
    'POTASSIUM',
    _re(r'potasyum|potassium|^\s*k\b'),
    unit: 'mmol/l',
    min: 1.5,
    max: 10,
    alsoAccepted: ['meq/l'],
  ),
  _Test(
    'TSH',
    _re(r'\btsh\b'),
    unit: 'miu/l',
    min: 0.001,
    max: 150,
    alsoAccepted: ['uiu/ml', 'miu/ml'],
  ),
  _Test(
    'VITAMIN_B12',
    _re(r'\bb\s*-?\s*12\b|vitamin\s*b\s*12|kobalamin|cobalamin'),
    unit: 'pg/ml',
    min: 30,
    max: 5000,
    alsoAccepted: ['ng/l'],
  ),
  _Test(
    'C_PEPTIDE',
    _re(r'c\s*-?\s*pepti[dt]'),
    unit: 'ng/ml',
    min: 0,
    max: 50,
  ),
  _Test(
    'GAD_ANTIBODY',
    _re(r'anti\s*-?\s*gad|gad\s*-?\s*(65\s*)?antikor|gad\s*-?\s*65'),
    unit: 'iu/ml',
    min: 0,
    max: 5000,
    alsoAccepted: ['u/ml'],
  ),
  _Test(
    'HEMOGLOBIN',
    _re(r'^\s*hemoglobin\b|^\s*haemoglobin\b|^\s*hgb\b|^\s*hb\b'),
    unit: 'g/dl',
    min: 3,
    max: 25,
  ),
];

/// Lower case, Turkish letters folded to ASCII (İ I ı -> i, ş -> s ...), so
/// "KREATİNİN", "Kreatinin" and an OCR's "KREATININ" all read "kreatinin".
String normaliseLabText(String text) {
  const folds = {
    'İ': 'i', 'I': 'i', 'ı': 'i', 'Ş': 's', 'ş': 's', 'Ğ': 'g', 'ğ': 'g',
    'Ü': 'u', 'ü': 'u', 'Ö': 'o', 'ö': 'o', 'Ç': 'c', 'ç': 'c', 'µ': 'u',
    'μ': 'u', '\u0307': '',
  };
  final buffer = StringBuffer();
  for (final rune in text.runes) {
    final char = String.fromCharCode(rune);
    buffer.write(folds[char] ?? char);
  }
  return buffer.toString().toLowerCase();
}

/// A value: digits with an optional decimal part ("7,2" or "7.2"); not part
/// of a longer number, and not the start of a range ("70-100").
final _number = RegExp(r'(?<![\d.,\-–]|[-–]\s+)([<>]?)\s?(\d{1,6}(?:[.,]\d{1,3})?)(?![\d.,]*\s*[-–]\s*\d)(?![\d])');

/// After a value: a separator with no digits after it ("2." for "2,1", "4."
/// for "4.6"), or a stray quote. Text recognition lost a digit; the value
/// would be wrong.
final _cutNumber = RegExp(r'''^([.,](?!\d)|["'`])''');

/// Letters text recognition mixes up in units, put right before the unit is
/// read: "mgldL" (/ read as l), "ulU/mL" and "mlU/L" (I read as l), "UIL"
/// (/ read as I).
String _repairUnits(String text) => text
    .replaceAllMapped(RegExp(r'\b(mg|mmol|umol|meq|ng|pg)[l1|i](dl|l|ml|g)\b'),
        (m) => '${m[1]}/${m[2]}')
    .replaceAllMapped(RegExp(r'\b([um])[l1|]u\s*/'), (m) => '${m[1]}iu/')
    .replaceAll(RegExp(r'\bu[il1|]l\b'), 'u/l');

/// Unit words after a value, normalised ("mg/dL" -> "mg/dl"); not the end
/// of a longer word.
final _unit = RegExp(
  r'(?<![a-z])(mmol\s*/\s*mol|mmol\s*/\s*l|meq\s*/\s*l|umol\s*/\s*l|mg\s*/\s*dl|mg\s*/\s*g|g\s*/\s*dl|'
  r'u\s*/\s*l|iu\s*/\s*l|iu\s*/\s*ml|u\s*/\s*ml|ng\s*/\s*ml|pg\s*/\s*ml|ng\s*/\s*l|'
  r'miu\s*/\s*l|uiu\s*/\s*ml|miu\s*/\s*ml|ml\s*/\s*(min|dk|dak)(\s*/\s*1[.,]73\s*m\s*[2²])?|%)',
);

String _cleanUnit(String unit) =>
    unit.replaceAll(RegExp(r'\s'), '').replaceAll(',', '.').replaceAll('²', '2');

/// Dates like 12.12.2026, 12/12/2026 or 2026-12-12.
final _date = RegExp(r'\b(\d{1,2})[./](\d{1,2})[./](\d{4})\b|\b(\d{4})-(\d{2})-(\d{2})\b');

/// Words of the line that says when the samples were taken.
final _sampleDateWords = RegExp(r'numune|alma|alinis|kabul|sample|collect|tarih|date');

/// A birth date is not the sample date.
final _birthDateWords = RegExp(r'dogum|birth');

/// Reads the values of a lab report. [now] is "today" (the date of the
/// samples cannot be after it).
ParsedLabReport parseLabReport(String text, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final readings = <LabReading>[];
  final found = <String>{};
  DateTime? sampleDate;
  DateTime? anyDate;

  for (final rawLine in text.split(RegExp(r'\r?\n'))) {
    final line = normaliseLabText(rawLine).replaceAll('\t', '   ');
    if (line.trim().isEmpty) {
      continue;
    }

    final date = _firstDate(line, today);
    if (date != null) {
      if (_birthDateWords.hasMatch(line)) {
        continue;
      }
      anyDate ??= date;
      if (sampleDate == null && _sampleDateWords.hasMatch(line)) {
        sampleDate = date;
      }
      // A line with a date is a header line, not a result.
      continue;
    }

    for (final reading in _readLine(_repairUnits(line), rawLine.trim())) {
      if (found.add(reading.code)) {
        readings.add(reading);
      }
    }
  }

  return ParsedLabReport(readings: readings, takenOn: sampleDate ?? anyDate);
}

/// The tests named on one line and their values. A line may hold more than
/// one test (a page printed in two columns: "Glukoz 104 mg/dL   ALT 18 U/L").
/// The line is split into its cells (text recognition puts three spaces
/// between the cells of a row); each test name, taken in priority order where
/// two overlap, owns the text up to the next name.
Iterable<LabReading> _readLine(String line, String rawLine) sync* {
  final cells = line.trim().replaceAll(RegExp(r'\s{3,}'), '\n');
  final names = <({_Test test, int start, int end})>[];
  for (final test in _tests) {
    for (final match in test.pattern.allMatches(cells)) {
      final overlaps = names.any((n) => match.start < n.end && n.start < match.end);
      if (!overlaps) {
        names.add((test: test, start: match.start, end: match.end));
      }
    }
  }
  names.sort((a, b) => a.start.compareTo(b.start));

  for (var i = 0; i < names.length; i++) {
    final name = names[i];
    final cellStart = cells.lastIndexOf('\n', name.start) + 1;
    final next = i + 1 < names.length ? names[i + 1].start : cells.length;
    final own = cells.substring(cellStart, next);
    if (name.test.unless?.hasMatch(own) ?? false) {
      continue;
    }
    final reading = _readValue(name.test, cells.substring(name.end, next), rawLine);
    if (reading != null) {
      yield reading;
    }
  }
}

/// A word of three letters or more that is not a unit: the name of another
/// test, or a result in words ("Negatif"). The value is not past it.
final _word = RegExp(r'[a-z]{3,}');

LabReading? _readValue(_Test test, String rest, String rawLine) {
  // Cells after the name: the rest of the name's own cell, then the others.
  final cells = rest.split('\n');
  for (var c = 0; c < cells.length; c++) {
    // "(HPLC)", "(2. saat)", "(70-100)": notes and ranges, never the value.
    final cell = cells[c].replaceAll(RegExp(r'\([^)]*\)'), ' ');
    final number = _number.firstMatch(cell);
    if (number == null) {
      if (c > 0 && _word.hasMatch(cell.replaceAll(_unit, ' '))) {
        return null;
      }
      continue;
    }
    if (c > 0 || number.start > 0) {
      final before = cell.substring(0, number.start).replaceAll(_unit, ' ');
      if (c > 0 && _word.hasMatch(before)) {
        return null;
      }
    }
    if (number.group(1)!.isNotEmpty) {
      // "<5" / ">90": not an exact value to suggest.
      return null;
    }
    final after = cell.substring(number.end);
    if (_cutNumber.hasMatch(after)) {
      return null;
    }
    // The unit is in the same cell or in the next one.
    final unitText = '$after ${c + 1 < cells.length ? cells[c + 1] : ''}';
    return _inUnit(test, double.parse(number.group(2)!.replaceAll(',', '.')),
        _unit.firstMatch(unitText), rawLine);
  }
  return null;
}

LabReading? _inUnit(_Test test, double value, RegExpMatch? unitMatch, String rawLine) {
  if (unitMatch != null) {
    final unit = _cleanUnit(unitMatch.group(0)!);
    final sameUnit = unit == test.unit ||
        test.alsoAccepted.contains(unit) ||
        // "mL/min/1.73m2" written without the body-surface part.
        (test.code == 'EGFR' && unit.startsWith('ml/'));
    if (!sameUnit) {
      final convert = test.convert[unit];
      if (convert == null) {
        return null;
      }
      value = convert(value);
    }
  }

  if (value < test.min || value > test.max) {
    return null;
  }
  return LabReading(code: test.code, value: value, line: rawLine);
}

DateTime? _firstDate(String line, DateTime today) {
  // "1O/12/2026": a letter O read for a zero.
  line = line.replaceAllMapped(RegExp(r'(?<=\d)o|o(?=\d)'), (_) => '0');
  for (final m in _date.allMatches(line)) {
    final int day, month, year;
    if (m.group(4) != null) {
      year = int.parse(m.group(4)!);
      month = int.parse(m.group(5)!);
      day = int.parse(m.group(6)!);
    } else {
      day = int.parse(m.group(1)!);
      month = int.parse(m.group(2)!);
      year = int.parse(m.group(3)!);
    }
    if (month < 1 || month > 12 || day < 1 || day > 31 || year < 2000) {
      continue;
    }
    final date = DateTime(year, month, day);
    if (date.month != month || date.isAfter(today)) {
      continue;
    }
    return date;
  }
  return null;
}
