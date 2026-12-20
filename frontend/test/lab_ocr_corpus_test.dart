// Scores the lab report parser on real on-device OCR output.
//
// test/fixtures/lab_ocr/<file>.json holds the lines Google ML Kit recognised
// on an Android emulator (text and corners) for each synthetic report of
// tool/lab_ocr/make_corpus.py (clean scan, phone photo, low resolution,
// scanned PDF); integration_test/lab_ocr_accuracy_test.dart produced them.
// They go through the app's own steps: linesInRows, then parseLabReport.
// truth.json holds the values printed on each report.
//
// A value is correct when the parser gives it exactly; wrong when it gives
// another value for that test; missed when it gives none; a false positive
// when it gives a test the report does not have. A wrong value or a false
// positive is worse than a miss: the patient might save it unchecked.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/painting.dart';
import 'package:gradia/data/lab_text_parser.dart';
import 'package:gradia/services/lab_document_reader.dart';

const _dir = 'test/fixtures/lab_ocr';

class _Score {
  int correct = 0, wrong = 0, missed = 0, falsePositive = 0;
  final problems = <String>[];

  int get expected => correct + wrong + missed;
  double get recall => expected == 0 ? 1 : correct / expected;
}

/// The app's text for a fixture: each page's lines put into rows.
String _recognisedText(String json) => [
      for (final page in jsonDecode(json) as List)
        linesInRows([
          for (final line in (page as List).cast<Map<String, dynamic>>())
            OcrLine(
              line['t'] as String,
              _rect(line['b'] as List),
              corners: line['c'] == null
                  ? null
                  : [
                      for (final p in line['c'] as List)
                        Offset(_d((p as List)[0]), _d(p[1])),
                    ],
            ),
        ]),
    ].join('\n');

double _d(Object? v) => (v as num).toDouble();

Rect _rect(List b) => Rect.fromLTWH(_d(b[0]), _d(b[1]), _d(b[2]), _d(b[3]));

void main() {
  final truth = (jsonDecode(File('$_dir/truth.json').readAsStringSync())
          as Map<String, dynamic>)
      .map((name, values) => MapEntry(
            name,
            (values as Map<String, dynamic>)
                .map((code, v) => MapEntry(code, (v as num).toDouble())),
          ));

  final total = _Score();
  final byVariant = <String, _Score>{};
  final byFile = <String, _Score>{};

  for (final entry in truth.entries) {
    final name = entry.key;
    final text = _recognisedText(File('$_dir/$name.json').readAsStringSync());
    final parsed = parseLabReport(text, now: DateTime(2026, 12, 20));
    final got = {for (final r in parsed.readings) r.code: r.value};
    final variant = name.split('__').last;
    final scores = [
      total,
      byVariant.putIfAbsent(variant, _Score.new),
      byFile.putIfAbsent(name, _Score.new),
    ];
    void count(void Function(_Score) f) => scores.forEach(f);

    entry.value.forEach((code, want) {
      final value = got[code];
      if (value == null) {
        count((s) => s.missed++);
        byFile[name]!.problems.add('missed $code=$want');
      } else if ((value - want).abs() < 1e-9) {
        count((s) => s.correct++);
      } else {
        count((s) => s.wrong++);
        byFile[name]!.problems.add('WRONG $code=$value (want $want)');
      }
    });
    got.forEach((code, value) {
      if (!entry.value.containsKey(code)) {
        count((s) => s.falsePositive++);
        byFile[name]!.problems.add('FALSE $code=$value');
      }
    });
  }

  String pct(double v) => '${(v * 100).toStringAsFixed(1)}%';
  // ignore: avoid_print
  print([
    'Lab OCR corpus: ${truth.length} files, ${total.expected} values',
    '  correct ${total.correct} (${pct(total.recall)}), wrong ${total.wrong}, '
        'missed ${total.missed}, false positives ${total.falsePositive}',
    for (final e in byVariant.entries)
      '  ${e.key.padRight(12)} ${pct(e.value.recall)} '
          '(${e.value.correct}/${e.value.expected}, wrong ${e.value.wrong}, '
          'false ${e.value.falsePositive})',
    for (final e in byFile.entries)
      if (e.value.problems.isNotEmpty) '  ${e.key}: ${e.value.problems.join(', ')}',
  ].join('\n'));

  test('no false positives, and no wrong value the parser could catch', () {
    expect(total.falsePositive, 0);
    // The only wrong value: at half resolution text recognition read "1,21"
    // as "1.2", a plausible value the text gives no way to doubt. The
    // patient checks every value against the report before saving.
    final wrong = [
      for (final e in byFile.entries)
        for (final p in e.value.problems)
          if (p.startsWith('WRONG')) '${e.key}: $p',
    ];
    expect(wrong, ['t6_kidney_panel__lowres.jpg: WRONG CREATININE=1.2 (want 1.21)']);
  });

  test('clean scans, PDFs and phone photos: every value is found', () {
    for (final v in ['scan.png', 'scanned.pdf', 'photo.jpg']) {
      expect(byVariant[v]!.recall, 1.0, reason: v);
    }
  });

  test('half resolution: at least 85% of values found', () {
    // The misses are digits text recognition lost ("39" for 139, "2." for
    // 2.1): out of range or cut, so they are left out, not suggested wrong.
    expect(byVariant['lowres.jpg']!.recall, greaterThanOrEqualTo(0.85));
  });
}
