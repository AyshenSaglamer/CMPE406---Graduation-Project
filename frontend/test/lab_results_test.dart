import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/data/lab_store.dart';
import 'package:gradia/screens/lab_results_screen.dart';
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
      (text: 'LDL Kolesterol', box: const Rect.fromLTWH(10, 100, 120, 20)),
      (text: 'HbA1c', box: const Rect.fromLTWH(10, 60, 60, 20)),
      (text: '135 mg/dL', box: const Rect.fromLTWH(300, 102, 90, 20)),
      (text: '7,2 %', box: const Rect.fromLTWH(300, 58, 60, 20)),
    ]);

    expect(text.split('\n'), ['HbA1c   7,2 %', 'LDL Kolesterol   135 mg/dL']);
  });
}
