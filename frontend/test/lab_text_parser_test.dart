import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/data/lab_text_parser.dart';

Map<String, double> values(String text) => {
      for (final r in parseLabReport(text, now: DateTime(2026, 12, 20)).readings)
        r.code: r.value,
    };

void main() {
  test('a typical Turkish report', () {
    const report = '''
ÖRNEK HASTANESİ BİYOKİMYA LABORATUVARI
Hasta: Nilsu I.   Doğum Tarihi: 01.02.2002
Numune Alma Tarihi: 15.12.2026 08:42
Test Adı              Sonuç   Birim     Referans Aralığı
GLUKOZ                112     mg/dL     70 - 100
HbA1c (HPLC)          7,2     %         4 - 6
LDL KOLESTEROL        135     mg/dL     0 - 130
HDL KOLESTEROL        48      mg/dL     > 40
TRİGLİSERİT           180     mg/dL     0 - 150
TOTAL KOLESTEROL      215     mg/dL     0 - 200
KREATİNİN             0,86    mg/dL     0,5 - 1,1
eGFR                  >90     mL/dk/1,73m²
ALT (SGPT)            22      U/L       0 - 35
AST (SGOT)            19      U/L       0 - 35
TSH                   2,15    µIU/mL    0,27 - 4,2
VİTAMİN B12           310     pg/mL     197 - 771
''';

    final parsed = parseLabReport(report, now: DateTime(2026, 12, 20));

    expect({for (final r in parsed.readings) r.code: r.value}, {
      'FASTING_GLUCOSE': 112,
      'HBA1C': 7.2,
      'LDL': 135,
      'HDL': 48,
      'TRIGLYCERIDES': 180,
      'TOTAL_CHOLESTEROL': 215,
      'CREATININE': 0.86,
      'ALT': 22,
      'AST': 19,
      'TSH': 2.15,
      'VITAMIN_B12': 310,
    });
    // ">90" is not an exact value, so eGFR is left for the patient.
    expect(parsed.takenOn, DateTime(2026, 12, 15));
  });

  test('English names and mmol units are converted', () {
    expect(
      values('''
Fasting glucose 6.2 mmol/L
HbA1c (IFCC) 55 mmol/mol
LDL cholesterol 3.1 mmol/L
Triglycerides 1.7 mmol/L
Creatinine 80 umol/L
'''),
      {
        'FASTING_GLUCOSE': 112,
        'HBA1C': 7.2,
        'LDL': 120,
        'TRIGLYCERIDES': 151,
        'CREATININE': 0.9,
      },
    );
  });

  test('a reference range alone is not a value', () {
    expect(values('Glukoz              70-100 mg/dL'), isEmpty);
    expect(values('Glukoz  70 - 100'), isEmpty);
  });

  test('urine and post-meal glucose are not fasting glucose', () {
    expect(
      values('''
İdrarda glukoz  Negatif
Tokluk kan şekeri (2. saat)  165 mg/dL
Glukoz 98 mg/dL
'''),
      {'POSTPRANDIAL_GLUCOSE_2H': 165, 'FASTING_GLUCOSE': 98},
    );
  });

  test('VLDL and non-HDL are not LDL / HDL', () {
    expect(values('VLDL 30 mg/dL\nNon-HDL kolesterol 160 mg/dL'), isEmpty);
  });

  test('a misread or unconvertible value is left out', () {
    // 72 % HbA1c is a misread; ng/dL is not a glucose unit.
    expect(values('HbA1c 72 %\nGlukoz 5 ng/dL'), isEmpty);
  });

  test('OCR spellings: HbAlc and upper-case dotless I', () {
    expect(values('HBALC 6,8\nKREATININ 1,02 MG/DL'),
        {'HBA1C': 6.8, 'CREATININE': 1.02});
  });

  test('each test is read once, from its first line', () {
    expect(values('LDL 140\nLDL 150'), {'LDL': 140});
  });

  test('a future or birth date is not the sample date', () {
    final parsed = parseLabReport(
      'Doğum tarihi 01.01.1990\nRapor tarihi 01.02.2027\nKabul: 18/12/2026',
      now: DateTime(2026, 12, 20),
    );
    expect(parsed.takenOn, DateTime(2026, 12, 18));
  });

  test('normaliseLabText folds Turkish letters', () {
    expect(normaliseLabText('AÇLIK KAN ŞEKERİ'), 'aclik kan sekeri');
    expect(normaliseLabText('Trİglİserİt µIU'), 'trigliserit uiu');
  });

  test('a row of a page printed in two columns gives both tests', () {
    expect(values('Glukoz   104   mg/dL   ALT   18   U/L'),
        {'FASTING_GLUCOSE': 104, 'ALT': 18});
    // HbA1c's own unit is missing; the mmol/L of the next test is not its.
    expect(values('HbA1c   5,9   Sodyum   141   mmol/L'),
        {'HBA1C': 5.9, 'SODIUM': 141});
  });

  test("another test's value is never taken", () {
    // Glukoz has no value here; 88 belongs to Ferritin, an unknown test.
    expect(values('Glukoz   Ferritin   88   ng/mL'), isEmpty);
    expect(values('İdrarda Glukoz   Negatif   Glukoz 95'), {'FASTING_GLUCOSE': 95});
  });

  test('a value cut by text recognition is left out', () {
    // "2." was "2,1" and "4." was "4.6": reading 2 or 4 would be wrong.
    expect(values('Triglycerides   2."   mmol/L\nPotassium   4.   mmol/L'), isEmpty);
    expect(values('LDL   135.   mg/dL'), isEmpty);
  });

  test('units misread by text recognition', () {
    expect(values('TSH   3,42 ulU/mL'), {'TSH': 3.42});
    expect(values('LDL   97   mgldL'), {'LDL': 97});
    expect(values('ALT   18   UIL\nTSH   1,87   mlU/L'), {'ALT': 18, 'TSH': 1.87});
  });

  test('test names misread by text recognition', () {
    expect(values('Açık Kan Şekeri   98 mg/dL'), {'FASTING_GLUCOSE': 98});
    expect(values('Hemoglobin Alc   6,1 %'), {'HBA1C': 6.1});
  });

  test('a letter O read for a zero in the sample date', () {
    final parsed = parseLabReport('Sample collected: 1O/12/2026',
        now: DateTime(2026, 12, 20));
    expect(parsed.takenOn, DateTime(2026, 12, 10));
  });
}
