import 'dart:convert';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/data/glucose_store.dart';
import 'package:gradia/data/lab_store.dart';
import 'package:gradia/data/patient_detail_store.dart';
import 'package:gradia/data/patient_summary_store.dart';
import 'package:gradia/data/recommendation_store.dart';
import 'package:gradia/services/api_client.dart';
import 'package:gradia/services/token_storage.dart';
import 'package:gradia/web/pages/patient_detail_page.dart';
import 'package:gradia/web/pages/patients_section.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final now = DateTime.now();
String ago(Duration d) => now.subtract(d).toUtc().toIso8601String();

/// The endpoints the detail page reads, for patient 7.
class FakeDetailBackend {
  Map<String, dynamic> member = {
    'patientId': 7,
    'firstName': 'Nil',
    'lastName': 'Su',
    'canViewGlucose': true,
    'canViewMeals': true,
    'canViewMedications': true,
    'canViewActivity': false,
    'canViewReports': false,
    'canReceiveAlerts': true,
    'canAddRecommendations': true,
    'managed': false,
  };
  List<Map<String, dynamic>> glucose = [
    {'id': 1, 'glucoseValue': 100, 'measurementTime': ago(const Duration(days: 3)), 'mealContext': 'FASTING'},
    {'id': 2, 'glucoseValue': 150, 'measurementTime': ago(const Duration(days: 2)), 'mealContext': 'AFTER_MEAL'},
    {'id': 3, 'glucoseValue': 60, 'measurementTime': ago(const Duration(days: 1)), 'mealContext': 'OTHER'},
    {'id': 4, 'glucoseValue': 250, 'measurementTime': ago(const Duration(hours: 2)), 'mealContext': 'OTHER'},
  ];
  List<Map<String, dynamic>> alerts = [
    {
      'id': 41, 'patientId': 7, 'alertType': 'LOW', 'severity': 'WARNING',
      'glucoseLogId': 3, 'valueMgdl': 60, 'message': 'Low glucose: 60 mg/dL',
      'status': 'OPEN', 'triggeredAt': ago(const Duration(days: 1)),
    },
  ];
  List<Map<String, dynamic>> notes = [
    {
      'id': 70, 'patientId': 7, 'clinicianId': 2, 'clinicianFirstName': 'Elif',
      'clinicianLastName': 'Demir', 'message': 'Walk 20 minutes after dinner.',
      'createdAt': ago(const Duration(days: 2)), 'readAt': ago(const Duration(days: 1)),
    },
  ];
  List<Map<String, dynamic>> labResults = [
    {'id': 90, 'testType': 'HBA1C', 'value': 8.1, 'unit': '%', 'takenAt': ago(const Duration(days: 5))},
    {'id': 91, 'testType': 'LDL', 'value': 88, 'unit': 'mg/dL', 'takenAt': ago(const Duration(days: 5))},
  ];
  List<Map<String, dynamic>> labDocuments = [
    {'id': 95, 'fileName': 'Tahlil Aralık.pdf', 'contentType': 'application/pdf', 'sizeBytes': 2048,
     'createdAt': ago(const Duration(days: 5))},
  ];
  final sentNotes = <String>[];
  final paths = <String>[];
  final patches = <String, dynamic>{};

  late final client = MockClient((request) async {
    final path = request.url.path.replaceFirst('/api/v1', '');
    paths.add('${request.method} $path');
    if (request.method == 'PATCH' && path == '/patients/7/alerts/41') {
      final status = (jsonDecode(request.body) as Map)['status'];
      patches[path] = status;
      return _json(200, {...alerts.first, 'status': status});
    }
    if (path == '/patients/7/recommendations' && request.method == 'POST') {
      final message = (jsonDecode(request.body) as Map)['message'] as String;
      sentNotes.add(message);
      final note = {
        'id': 71, 'patientId': 7, 'clinicianId': 2, 'clinicianFirstName': 'Elif',
        'clinicianLastName': 'Demir', 'message': message,
        'createdAt': now.toUtc().toIso8601String(), 'readAt': null,
      };
      notes = [note, ...notes];
      return _json(201, note);
    }
    if (path == '/patients/7/lab-documents/95/file') {
      return http.Response.bytes(utf8.encode('%PDF-1.7'), 200,
          headers: {'content-type': 'application/pdf'});
    }
    switch (path) {
      case '/lab-test-types':
        return _json(200, [
          {'code': 'HBA1C', 'displayNameEn': 'HbA1c', 'defaultUnit': '%', 'targetMax': 7},
          {'code': 'LDL', 'displayNameEn': 'LDL cholesterol', 'defaultUnit': 'mg/dL', 'targetMax': 100},
        ]);
      case '/patients/7/lab-results':
        return _page(labResults);
      case '/patients/7/lab-documents':
        return _page(labDocuments);
      case '/patients/7/recommendations':
        return _page(notes);
      case '/care-team/patients':
        return _json(200, [member]);
      case '/patients/7/overview':
        return _json(200, {
          'patientId': 7, 'firstName': 'Nil', 'lastName': 'Su', 'ageYears': 34,
          'diabetesType': 'TYPE_1', 'targetMinMgdl': 70, 'targetMaxMgdl': 180,
          'lastGlucoseMgdl': 250, 'openAlerts': 1,
        });
      case '/patients/7/glucose-logs':
        return _page(glucose);
      case '/patients/7/meal-logs':
        return _page([
          {'id': 5, 'mealType': 'LUNCH', 'eatenAt': ago(const Duration(hours: 5)), 'description': 'Lentil soup', 'carbsG': 45},
        ]);
      case '/patients/7/insulin-logs':
        return _page([
          {'id': 6, 'doseUnits': 4, 'insulinType': 'RAPID', 'administeredAt': ago(const Duration(hours: 4))},
        ]);
      case '/patients/7/alerts':
        return _page(alerts);
      case '/care-team/patients/summary':
        return _json(200, [
          {'patientId': 7, 'firstName': 'Nil', 'lastName': 'Su', 'canViewGlucose': true,
           'canReceiveAlerts': true, 'needsAttention': true, 'openAlerts': 1},
        ]);
    }
    return _json(404, {'status': 404, 'detail': 'Not found'});
  });

  static http.Response _page(List<Map<String, dynamic>> items) =>
      _json(200, {'items': items, 'page': 0, 'size': 200, 'totalElements': items.length, 'totalPages': 1});

  static http.Response _json(int status, Object body) => http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        status,
        headers: {'content-type': 'application/json'},
      );
}

void main() {
  late FakeDetailBackend backend;
  late PatientDetailStore store;
  late RecommendationStore notesStore;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await TokenStorage.save(
      token: 'token-2',
      expiresInSeconds: 3600,
      userJson: jsonEncode({
        'id': 2, 'firstName': 'Elif', 'lastName': 'Demir',
        'email': 'doctor@example.com', 'role': 'CLINICIAN',
      }),
    );
    backend = FakeDetailBackend();
    final api = ApiClient(httpClient: backend.client);
    store = PatientDetailStore(api: api);
    notesStore = RecommendationStore(api: api);
  });

  Future<void> pump(WidgetTester tester, Widget page, {double width = 1400}) async {
    tester.view.physicalSize = Size(width, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: page)),
    ));
    await tester.pumpAndSettle();
  }

  final downloads = <(String, String, int)>[];

  Widget detail({VoidCallback? onBack}) => PatientDetailPage(
        patientId: 7,
        name: 'Nil Su',
        store: store,
        notesStore: notesStore,
        labStore: LabStore(api: ApiClient(httpClient: backend.client), patientId: 7),
        labDownload: (bytes, name, type) async =>
            downloads.add((name, type, bytes.length)),
        now: now,
        onBack: onBack ?? () {},
      );

  testWidgets('without the reports permission lab results are not read',
      (tester) async {
    await pump(tester, detail());

    expect(find.text('This patient does not share their reports and lab '
        'results with you.'), findsOneWidget);
    expect(backend.paths.where((p) => p.contains('lab')), isEmpty);
  });

  testWidgets('with the reports permission the doctor sees lab results and '
      'downloads a report', (tester) async {
    backend.member = {...backend.member, 'canViewReports': true};
    downloads.clear();
    await pump(tester, detail());

    expect(find.text('Lab results and reports'), findsOneWidget);
    expect(find.text('HbA1c'), findsOneWidget);
    expect(find.text('8.1 %'), findsOneWidget);
    expect(find.text('High'), findsOneWidget);
    expect(find.text('LDL cholesterol'), findsOneWidget);
    expect(find.text('In range'), findsOneWidget);
    expect(find.text('Tahlil Aralık.pdf'), findsOneWidget);
    // A doctor cannot delete the patient's uploads.
    expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);

    await tester.tap(find.text('Download'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    expect(backend.paths, contains('GET /patients/7/lab-documents/95/file'));
    expect(downloads, [('Tahlil Aralık.pdf', 'application/pdf', 8)]);
  });

  testWidgets('many results are folded behind "Show all"', (tester) async {
    backend.member = {...backend.member, 'canViewReports': true};
    backend.labResults = [
      for (var i = 0; i < 12; i++)
        {'id': 100 + i, 'testType': 'LDL', 'value': 90 + i, 'unit': 'mg/dL',
         'takenAt': ago(Duration(days: 10 + i))},
    ];
    await pump(tester, detail());

    expect(find.text('LDL cholesterol'), findsNWidgets(8));
    await tester.tap(find.text('Show all 12 results'));
    await tester.pumpAndSettle();
    expect(find.text('LDL cholesterol'), findsNWidgets(12));
  });

  group('GlucoseStats', () {
    GlucoseRecord r(double v) => GlucoseRecord(
        id: 1, value: v, dateTime: now, measurementTime: 'Other');

    test('time in / below / above the target range, mean, GMI', () {
      final s = GlucoseStats.of([r(100), r(150), r(60), r(250)],
          targetMin: 70, targetMax: 180)!;
      expect(s.readings, 4);
      expect(s.mean, 140);
      expect(s.timeInRangePct, 50);
      expect(s.timeBelowRangePct, 25);
      expect(s.timeAboveRangePct, 25);
      expect(s.gmiPct, closeTo(6.66, 0.01));
      expect(s.min, 60);
      expect(s.max, 250);
      expect(s.cvPct, isNotNull);
    });

    test('no readings, no stats; one reading, no variability', () {
      expect(GlucoseStats.of([], targetMin: 70, targetMax: 180), isNull);
      expect(GlucoseStats.of([r(120)], targetMin: 70, targetMax: 180)!.cvPct, isNull);
    });
  });

  testWidgets('shows the patient, what they share, stats, chart, alerts and logs',
      (tester) async {
    await pump(tester, detail());

    expect(find.text('Nil Su'), findsOneWidget);
    expect(find.textContaining('34 years'), findsOneWidget);
    expect(find.text('Insulin & medications'), findsOneWidget);
    // Time in range 50 %, below 25 %, above 25 %, average 140.
    expect(find.text('50 %'), findsOneWidget);
    expect(find.text('140 mg/dL'), findsOneWidget);
    expect(find.byType(LineChart), findsOneWidget);
    expect(find.text('Low · 60 mg/dL'), findsOneWidget);
    expect(find.text('1 open'), findsOneWidget);
    expect(find.text('Lunch · 45 g carbs'), findsOneWidget);
    expect(find.text('4 units insulin'), findsOneWidget);
    expect(find.text('Not shared: activity.'), findsOneWidget);
    // Activity is not shared, so it is never asked for.
    expect(backend.paths, isNot(contains('GET /patients/7/activity-logs')));
  });

  testWidgets('the doctor sees earlier notes and sends a new one',
      (tester) async {
    await pump(tester, detail());

    expect(find.text('Walk 20 minutes after dinner.'), findsOneWidget);
    expect(find.text('Dr. Elif Demir'), findsOneWidget);
    expect(find.text('Read'), findsOneWidget);
    // Empty text cannot be sent.
    final send = find.widgetWithText(FilledButton, 'Send note');
    expect(tester.widget<FilledButton>(send).onPressed, isNull);

    await tester.enterText(find.byType(TextField), '  Check before driving. ');
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();

    expect(backend.sentNotes, ['Check before driving.']);
    expect(find.text('Check before driving.'), findsOneWidget);
    expect(find.text('Not read yet'), findsOneWidget);
    expect(find.text('Note sent to the patient.'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
  });

  testWidgets('an alert can be marked seen and resolved', (tester) async {
    await pump(tester, detail());

    await tester.tap(find.text('Mark seen'));
    await tester.pumpAndSettle();

    expect(backend.patches['/patients/7/alerts/41'], 'ACKNOWLEDGED');
    expect(find.text('Mark seen'), findsNothing);
    expect(find.textContaining('Seen'), findsOneWidget);
    expect(find.text('Resolve'), findsOneWidget);
  });

  testWidgets('without glucose and alerts permission those parts say so',
      (tester) async {
    backend.member = {
      ...backend.member,
      'canViewGlucose': false,
      'canReceiveAlerts': false,
    };
    await pump(tester, detail());

    expect(find.textContaining('does not share their glucose'), findsOneWidget);
    expect(find.textContaining('does not share their alerts'), findsOneWidget);
    expect(backend.paths, isNot(contains('GET /patients/7/overview')));
    expect(backend.paths, isNot(contains('GET /patients/7/glucose-logs')));
    expect(backend.paths, isNot(contains('GET /patients/7/alerts')));
  });

  testWidgets('a patient who left the care list gets a clear message',
      (tester) async {
    backend.member = {...backend.member, 'patientId': 99};
    await pump(tester, detail());

    expect(find.text('This patient no longer shares their data with you.'),
        findsOneWidget);
  });

  testWidgets('another period reloads the logs', (tester) async {
    await pump(tester, detail());
    final before = backend.paths.where((p) => p.endsWith('glucose-logs')).length;

    await tester.tap(find.text('30 days'));
    await tester.pumpAndSettle();

    expect(backend.paths.where((p) => p.endsWith('glucose-logs')).length, before + 1);
    expect(find.text('Glucose, last 30 days'), findsOneWidget);
  });

  testWidgets('the Patients section opens a patient and goes back',
      (tester) async {
    final api = ApiClient(httpClient: backend.client);
    await pump(
      tester,
      PatientsSection(
        summaryStore: PatientSummaryStore(api: api),
        detailStore: PatientDetailStore(api: api),
        notesStore: RecommendationStore(api: api),
      ),
    );

    await tester.tap(find.text('Nil Su'));
    await tester.pumpAndSettle();
    expect(find.text('All patients'), findsOneWidget);
    expect(find.byType(PatientDetailPage), findsOneWidget);

    await tester.tap(find.text('All patients'));
    await tester.pumpAndSettle();
    expect(find.byType(PatientDetailPage), findsNothing);
    expect(find.text('Search patients'), findsOneWidget);
  });

  testWidgets('a narrow window stacks alerts above the logs', (tester) async {
    await pump(tester, detail(), width: 800);

    final alerts = tester.getTopLeft(find.text('Low · 60 mg/dL'));
    final logs = tester.getTopLeft(find.text('Meals, insulin and activity'));
    expect(logs.dy, greaterThan(alerts.dy));
  });
}
