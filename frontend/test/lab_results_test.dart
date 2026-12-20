import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/data/lab_store.dart';
import 'package:gradia/data/lab_trends.dart';
import 'package:gradia/screens/lab_results_screen.dart';
import 'package:gradia/screens/lab_trend_screen.dart';
import 'package:gradia/services/api_client.dart';
import 'package:gradia/services/auth_service.dart';
import 'package:gradia/services/lab_document_reader.dart';
import 'package:gradia/services/token_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Test-only stand-in for the lab endpoints of patient 7: the catalogue,
/// lab-results (LabResultController) and lab-documents
/// (LabDocumentController).
class FakeBackend {
  final requests = <http.Request>[];
  final results = <Map<String, dynamic>>[];
  final documents = <Map<String, dynamic>>[];
  final files = <int, List<int>>{};
  var _nextId = 300;

  /// Requests ("POST lab-results") that fail once: null = no connection,
  /// else that status with a problem detail.
  final failOnce = <String, int?>{};

  static final types = [
    {'code': 'HBA1C', 'displayNameEn': 'HbA1c', 'defaultUnit': '%', 'targetMax': 7},
    {'code': 'LDL', 'displayNameEn': 'LDL cholesterol', 'defaultUnit': 'mg/dL', 'targetMax': 100},
    {'code': 'FASTING_GLUCOSE', 'displayNameEn': 'Fasting glucose', 'defaultUnit': 'mg/dL', 'targetMin': 80, 'targetMax': 130},
  ];

  static http.Response _json(int status, Object body) => http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json'},
      );

  static Map<String, dynamic> _page(List<Map<String, dynamic>> items) =>
      {'items': items, 'page': 0, 'size': 100, 'totalElements': items.length, 'totalPages': 1};

  late final client = MockClient((request) async {
    requests.add(request);
    final path = request.url.path;
    const base = '/api/v1/patients/7';

    final key = '${request.method} ${path.split('/').last}';
    if (failOnce.containsKey(key)) {
      final status = failOnce.remove(key);
      if (status == null) {
        throw http.ClientException('Network is unreachable', request.url);
      }
      return _json(status, {'detail': 'Rejected with $status'});
    }

    if (path == '/api/v1/lab-test-types') {
      return _json(200, types);
    }
    if (path == '$base/lab-results') {
      if (request.method == 'GET') {
        return _json(200, _page(results));
      }
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final unit = types.firstWhere((t) => t['code'] == body['testType'])['defaultUnit'];
      final saved = {
        'id': _nextId++,
        'patientId': 7,
        ...body,
        'unit': unit,
        'source': 'MANUAL',
      };
      results.insert(0, saved);
      return _json(201, saved);
    }
    if (path == '$base/lab-documents') {
      if (request.method == 'GET') {
        return _json(200, _page(documents));
      }
      final id = _nextId++;
      final body = latin1.decode(request.bodyBytes);
      final name = RegExp(r'filename="([^"]+)"').firstMatch(body)!.group(1)!;
      final saved = {
        'id': id,
        'patientId': 7,
        'fileName': name,
        'contentType': name.endsWith('.pdf') ? 'application/pdf' : 'image/jpeg',
        'sizeBytes': 4,
        'takenAt': request.url.queryParameters['takenAt'],
        'uploadedBy': 7,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
      };
      documents.insert(0, saved);
      return _json(201, saved);
    }
    final doc = RegExp('^$base/lab-documents/(\\d+)(/file)?\$').firstMatch(path);
    if (doc != null) {
      final id = int.parse(doc.group(1)!);
      if (request.method == 'DELETE') {
        documents.removeWhere((d) => d['id'] == id);
        return http.Response('', 204);
      }
      return http.Response.bytes(files[id] ?? [1, 2, 3], 200,
          headers: {'content-type': 'image/jpeg'});
    }
    final result = RegExp('^$base/lab-results/(\\d+)\$').firstMatch(path);
    if (result != null && request.method == 'DELETE') {
      results.removeWhere((r) => r['id'] == int.parse(result.group(1)!));
      return http.Response('', 204);
    }
    return _json(404, {'detail': 'Not found'});
  });
}

class FakeReader implements LabDocumentReader {
  FakeReader(this.text);

  final String? text;
  final files = <PickedLabFile>[];

  @override
  Future<String> read(PickedLabFile file) async {
    files.add(file);
    final t = text;
    if (t == null) {
      throw Exception('text recognition failed');
    }
    return t;
  }
}

/// A "photo" whose first bytes are a JPEG's.
final photo = PickedLabFile(
  bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]),
  fileName: 'lab-report.jpg',
);

void main() {
  late FakeBackend backend;
  late LabStore store;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await TokenStorage.save(
      token: 'test-token',
      expiresInSeconds: 3600,
      userJson: jsonEncode({
        'id': 7,
        'firstName': 'Nil',
        'lastName': 'Su',
        'email': 'n@example.com',
        'role': 'PATIENT',
      }),
    );
    await authService.restoreSession();
    backend = FakeBackend();
    store = LabStore(api: ApiClient(httpClient: backend.client));
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
    }
  }

  void bigScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(900, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> open(
    WidgetTester tester, {
    PickedLabFile? picked,
    FakeReader? reader,
  }) async {
    bigScreen(tester);
    await tester.pumpWidget(MaterialApp(
      home: LabResultsScreen(
        store: store,
        pickFile: (_) async => picked,
        reader: reader ?? FakeReader(''),
      ),
    ));
    await settle(tester);
  }

  Future<void> choose(WidgetTester tester, String option) async {
    await tester.tap(find.text('Add lab results'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(option));
    await settle(tester);
  }

  testWidgets('lists results with their target status and the reports',
      (tester) async {
    backend.results.addAll([
      {'id': 1, 'testType': 'HBA1C', 'value': 7.8, 'unit': '%', 'takenAt': '2026-12-15T06:00:00Z'},
      {'id': 2, 'testType': 'LDL', 'value': 90, 'unit': 'mg/dL', 'takenAt': '2026-12-15T06:00:00Z'},
    ]);
    backend.documents.add({
      'id': 5,
      'fileName': 'Tahlil Aralık.pdf',
      'contentType': 'application/pdf',
      'sizeBytes': 2048,
      'createdAt': '2026-12-15T07:00:00Z',
    });

    await open(tester);

    expect(find.text('HbA1c'), findsOneWidget);
    expect(find.text('7.8 %'), findsOneWidget);
    expect(find.text('High'), findsOneWidget);
    expect(find.text('LDL cholesterol'), findsOneWidget);
    expect(find.text('In range'), findsOneWidget);
    expect(find.text('Tahlil Aralık.pdf'), findsOneWidget);
  });

  group('trend', () {
    Map<String, dynamic> result(int id, String test, num value, String at,
            {String? unit}) =>
        {
          'id': id,
          'testType': test,
          'value': value,
          'unit': unit ?? (test == 'HBA1C' ? '%' : 'mg/dL'),
          'takenAt': at,
        };

    void history() => backend.results.addAll([
          result(1, 'HBA1C', 8.6, '2026-06-10T06:00:00Z'),
          result(2, 'HBA1C', 8.2, '2026-09-14T06:00:00Z'),
          result(3, 'HBA1C', 7.8, '2026-12-14T06:00:00Z'),
          result(4, 'LDL', 138, '2026-12-14T06:00:00Z'),
        ]);

    test('results are grouped per test, latest test first, newest first', () {
      LabResultRecord r(Map<String, dynamic> j) => LabResultRecord.fromJson(j);
      final types = [
        for (final t in FakeBackend.types) LabTestType.fromJson(t),
      ];
      final trends = labTrends([
        r(result(1, 'LDL', 120, '2026-03-01T06:00:00Z')),
        r(result(2, 'HBA1C', 8.2, '2026-09-14T06:00:00Z')),
        r(result(3, 'HBA1C', 7.8, '2026-12-14T06:00:00Z')),
        r(result(4, 'FASTING_GLUCOSE', 142, '2026-12-14T06:00:00Z')),
      ], types);

      // Same day: catalogue order (HbA1c before fasting glucose).
      expect(trends.map((t) => t.code), ['HBA1C', 'FASTING_GLUCOSE', 'LDL']);
      final a1c = trends.first;
      expect(a1c.latest.value, 7.8);
      expect(a1c.previous!.value, 8.2);
      expect(a1c.change, closeTo(-0.4, 1e-9));
      expect(a1c.chartPoints.map((p) => p.value), [8.2, 7.8]);
      expect(labChangeText(a1c), 'Down 0.4 % since 14/09/2026');
      expect(labChangeText(trends[2]), isNull);
    });

    test('a result in another unit is not compared or drawn', () {
      final trend = LabTrend(code: 'GLUCOSE', type: null, results: [
        LabResultRecord.fromJson(
            result(2, 'GLUCOSE', 7.9, '2026-12-14T06:00:00Z', unit: 'mmol/L')),
        LabResultRecord.fromJson(
            result(1, 'GLUCOSE', 142, '2026-09-14T06:00:00Z')),
      ]);

      expect(trend.change, isNull);
      expect(trend.chartPoints, hasLength(1));
    });

    testWidgets('one card per test with the change since the last result',
        (tester) async {
      history();
      await open(tester);

      expect(find.text('HbA1c'), findsOneWidget);
      expect(find.text('7.8 %'), findsOneWidget);
      expect(find.text('Down 0.4 % since 14/09/2026'), findsOneWidget);
      // Older HbA1c values are in the trend, not repeated in the list.
      expect(find.text('8.2 %'), findsNothing);
      expect(find.byType(LabTrendChart), findsOneWidget);
      // LDL has one result: its date, no chart.
      expect(find.text('LDL cholesterol'), findsOneWidget);
      expect(find.text('14/12/2026'), findsOneWidget);
    });

    testWidgets('a card opens the chart and every result of that test',
        (tester) async {
      history();
      await open(tester);

      await tester.tap(find.text('HbA1c'));
      await settle(tester);

      expect(find.byType(LabTrendScreen), findsOneWidget);
      expect(find.text('Latest · 14/12/2026'), findsOneWidget);
      expect(find.text('Target below 7 %'), findsOneWidget);
      expect(find.text('Last year · 3 results'), findsOneWidget);
      expect(find.byType(LabTrendChart), findsOneWidget);
      expect(find.text('8.6 %'), findsOneWidget);
      expect(find.text('8.2 %'), findsOneWidget);
      expect(find.text('Green band: general target range'), findsOneWidget);
    });

    testWidgets('a result is deleted in the trend view', (tester) async {
      history();
      await open(tester);
      await tester.tap(find.text('HbA1c'));
      await settle(tester);

      await tester.tap(find.byTooltip('Delete result').first);
      await tester.pumpAndSettle();
      expect(find.text('Delete this result?'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await settle(tester);

      expect(backend.requests.last.method, 'DELETE');
      expect(backend.requests.last.url.path,
          '/api/v1/patients/7/lab-results/3');
      // 8.2 is now the latest, compared with 8.6.
      expect(find.text('Latest · 14/09/2026'), findsOneWidget);
      expect(find.text('Down 0.4 % since 10/06/2026'), findsOneWidget);
    });

    testWidgets('a test with one result explains that a trend needs two',
        (tester) async {
      backend.results.add(result(4, 'LDL', 138, '2026-12-14T06:00:00Z'));
      await open(tester);
      await tester.tap(find.text('LDL cholesterol'));
      await settle(tester);

      expect(find.textContaining('Only one result so far'), findsOneWidget);
      expect(find.byType(LabTrendChart), findsNothing);
      expect(find.text('High'), findsNWidgets(2));
    });
  });

  testWidgets('a photo is read, checked and saved with its values',
      (tester) async {
    final reader = FakeReader('''
Numune alma tarihi: 15.12.2026
HbA1c      7,2   %
LDL Kolesterol   135 mg/dL   0-130
''');
    await open(tester, picked: photo, reader: reader);

    await choose(tester, 'Take a photo of the report');

    expect(reader.files.single.fileName, 'lab-report.jpg');
    expect(find.text('Check Lab Results'), findsOneWidget);
    expect(find.textContaining('2 values were read'), findsOneWidget);
    expect(find.text('7.2'), findsOneWidget);
    expect(find.text('135'), findsOneWidget);

    await tester.tap(find.text('Save Lab Results'));
    await settle(tester);

    final upload = backend.requests.firstWhere(
        (r) => r.method == 'POST' && r.url.path.endsWith('/lab-documents'));
    expect(upload.url.queryParameters['takenAt'], startsWith('2026-12-15T'));
    final posts = backend.requests
        .where((r) => r.method == 'POST' && r.url.path.endsWith('/lab-results'))
        .map((r) => jsonDecode(r.body) as Map<String, dynamic>)
        .toList();
    expect(posts.map((p) => p['testType']), ['HBA1C', 'LDL']);
    expect(posts.map((p) => p['value']), [7.2, 135]);
    expect(posts.first['notes'], 'Read from lab report lab-report.jpg');
    expect(posts.first.containsKey('unit'), isFalse);

    // Back on the list with the new values and the report.
    expect(find.text('Lab Results'), findsOneWidget);
    expect(find.text('7.2 %'), findsOneWidget);
    expect(find.text('lab-report.jpg'), findsOneWidget);
  });

  testWidgets('when nothing can be read the report is kept and values are typed',
      (tester) async {
    await open(tester, picked: photo, reader: FakeReader(null));

    await choose(tester, 'Choose a photo');

    expect(find.textContaining('No values could be read'), findsOneWidget);

    await tester.tap(find.byKey(const Key('labTest0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fasting glucose').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('labValue0')), '104');
    await tester.tap(find.text('Save Lab Results'));
    await settle(tester);

    expect(backend.documents, hasLength(1));
    expect(backend.results.single['testType'], 'FASTING_GLUCOSE');
    expect(backend.results.single['value'], 104);
  });

  testWidgets('a value without a test is not saved', (tester) async {
    await open(tester);
    await choose(tester, 'Enter values by hand');

    await tester.enterText(find.byKey(const Key('labValue0')), '6.5');
    await tester.tap(find.text('Save Lab Results'));
    await settle(tester);

    expect(find.text('Please choose the test for every value.'), findsOneWidget);
    expect(backend.requests.where((r) => r.method == 'POST'), isEmpty);
  });

  testWidgets('a report can be deleted', (tester) async {
    backend.documents.add({
      'id': 5,
      'fileName': 'old.pdf',
      'contentType': 'application/pdf',
      'sizeBytes': 10,
      'createdAt': '2026-12-15T07:00:00Z',
    });
    await open(tester);

    await tester.tap(find.byTooltip('Delete report'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await settle(tester);

    expect(backend.requests.last.method, 'DELETE');
    expect(backend.requests.last.url.path, '/api/v1/patients/7/lab-documents/5');
    expect(find.text('old.pdf'), findsNothing);
  });

  test('text recognition lines are put back into table rows', () {
    final text = linesInRows([
      const OcrLine('LDL Kolesterol', Rect.fromLTWH(10, 100, 120, 20)),
      const OcrLine('HbA1c', Rect.fromLTWH(10, 60, 60, 20)),
      const OcrLine('135 mg/dL', Rect.fromLTWH(300, 102, 90, 20)),
      const OcrLine('7,2 %', Rect.fromLTWH(300, 58, 60, 20)),
    ]);

    expect(text.split('\n'), ['HbA1c   7,2 %', 'LDL Kolesterol   135 mg/dL']);
  });

  test('rows of a tilted photo are found', () {
    // A page turned by 3 degrees: across 600 px the value of a row sits
    // 31 px higher than its name, more than the 30 px between rows.
    const tilt = -3 * math.pi / 180;
    OcrLine at(String text, double x, double y) {
      final rx = x * math.cos(tilt) - y * math.sin(tilt);
      final ry = x * math.sin(tilt) + y * math.cos(tilt);
      return OcrLine(text, Rect.fromLTWH(rx, ry, 80, 18), corners: [
        Offset(rx, ry), Offset(rx + 80, ry), Offset(rx + 80, ry + 18), Offset(rx, ry + 18),
      ]);
    }

    final text = linesInRows([
      for (final (i, name) in ['Glukoz', 'HbA1c', 'LDL', 'HDL'].indexed) ...[
        at(name, 10, 100.0 + 30 * i),
        at('${100 + i}', 610, 100.0 + 30 * i),
      ],
    ]);

    expect(text.split('\n'), ['Glukoz   100', 'HbA1c   101', 'LDL   102', 'HDL   103']);
  });

  testWidgets('a file over 10 MB is refused before it is read', (tester) async {
    final reader = FakeReader('HbA1c 7,2 %');
    final big = PickedLabFile(
      bytes: Uint8List(labFileMaxBytes + 1),
      fileName: 'scan.pdf',
    );
    await open(tester, picked: big, reader: reader);

    await choose(tester, 'Choose a PDF');

    expect(find.text('The file must be at most 10 MB.'), findsOneWidget);
    expect(reader.files, isEmpty);
    expect(find.text('Check Lab Results'), findsNothing);
    expect(backend.requests.where((r) => r.method == 'POST'), isEmpty);
  });

  testWidgets('a file that cannot be opened gives a message', (tester) async {
    bigScreen(tester);
    await tester.pumpWidget(MaterialApp(
      home: LabResultsScreen(
        store: store,
        pickFile: (_) async => throw const FormatException('broken file'),
        reader: FakeReader(''),
      ),
    ));
    await settle(tester);

    await choose(tester, 'Choose a PDF');

    expect(find.text('The file could not be opened.'), findsOneWidget);
    expect(find.text('Check Lab Results'), findsNothing);
  });

  testWidgets('no connection while saving: the report is not uploaded twice',
      (tester) async {
    await open(tester, picked: photo, reader: FakeReader('HbA1c 7,2 %\nLDL 135 mg/dL'));
    await choose(tester, 'Take a photo of the report');

    // The report goes up, then the connection drops at the first value.
    backend.failOnce['POST lab-results'] = null;
    await tester.tap(find.text('Save Lab Results'));
    await settle(tester);

    expect(find.textContaining('Some values were saved, the rest were not'),
        findsOneWidget);
    expect(find.textContaining('Cannot reach the server'), findsOneWidget);
    expect(find.text('Check Lab Results'), findsOneWidget);
    expect(backend.documents, hasLength(1));
    expect(backend.results, isEmpty);

    // Saving again sends only the values.
    await tester.tap(find.text('Save Lab Results'));
    await settle(tester);

    expect(backend.documents, hasLength(1));
    expect(backend.results.map((r) => r['testType']), ['LDL', 'HBA1C']);
    expect(find.text('Lab Results'), findsOneWidget);
  });

  testWidgets('a report the server refuses is not lost from the screen',
      (tester) async {
    await open(tester, picked: photo, reader: FakeReader('HbA1c 7,2 %'));
    await choose(tester, 'Choose a photo');

    backend.failOnce['POST lab-documents'] = 413;
    await tester.tap(find.text('Save Lab Results'));
    await settle(tester);

    expect(find.text('Rejected with 413'), findsOneWidget);
    expect(find.text('Check Lab Results'), findsOneWidget);
    expect(find.text('7.2'), findsOneWidget);
    expect(backend.results, isEmpty);

    await tester.tap(find.text('Save Lab Results'));
    await settle(tester);
    expect(backend.documents, hasLength(1));
    expect(backend.results.single['testType'], 'HBA1C');
  });
}
