import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/data/patient_summary_store.dart';
import 'package:gradia/services/api_client.dart';
import 'package:gradia/services/token_storage.dart';
import 'package:gradia/web/pages/patients_page.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// GET /care-team/patients/summary as the backend answers it.
class FakeSummaryBackend {
  List<Map<String, dynamic>> rows = [];
  int status = 200;
  final requested = <Uri>[];

  late final client = MockClient((request) async {
    requested.add(request.url);
    if (status != 200) {
      return _json(status, {'status': status, 'detail': 'Server error'});
    }
    if (request.url.path == '/api/v1/care-team/patients/summary') {
      return _json(200, rows);
    }
    return _json(404, {'status': 404, 'detail': 'Not found'});
  });

  static http.Response _json(int status, Object body) => http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        status,
        headers: {'content-type': 'application/json'},
      );
}

Map<String, dynamic> summary(
  int id,
  String first,
  String last, {
  bool glucose = true,
  bool alerts = true,
  int? lastGlucose = 120,
  double? tir = 80,
  double? tbr = 2,
  double? tar = 18,
  int openAlerts = 0,
  bool attention = false,
}) =>
    {
      'patientId': id,
      'firstName': first,
      'lastName': last,
      'managed': false,
      'diabetesType': 'TYPE_1',
      'targetMinMgdl': 70,
      'targetMaxMgdl': 180,
      'canViewGlucose': glucose,
      'canReceiveAlerts': alerts,
      'lastGlucoseMgdl': glucose ? lastGlucose : null,
      'lastGlucoseAt': glucose && lastGlucose != null
          ? DateTime.now().toUtc().subtract(const Duration(hours: 2)).toIso8601String()
          : null,
      'readings': glucose ? (tir == null ? 0 : 40) : null,
      'meanMgdl': glucose && tir != null ? 140.0 : null,
      'timeInRangePct': glucose ? tir : null,
      'timeBelowRangePct': glucose ? tbr : null,
      'timeAboveRangePct': glucose ? tar : null,
      'openAlerts': alerts ? openAlerts : null,
      'needsAttention': attention,
    };

void main() {
  late FakeSummaryBackend backend;
  late PatientSummaryStore store;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    // A signed-in doctor: the summary is an authenticated request.
    await TokenStorage.save(
      token: 'token-2',
      expiresInSeconds: 3600,
      userJson: jsonEncode({
        'id': 2,
        'firstName': 'Elif',
        'lastName': 'Demir',
        'email': 'doctor@example.com',
        'role': 'CLINICIAN',
      }),
    );
    backend = FakeSummaryBackend();
    store = PatientSummaryStore(api: ApiClient(httpClient: backend.client));
  });

  Future<void> pump(WidgetTester tester,
      {double width = 1300, ValueChanged<PatientSummary>? onOpen}) async {
    tester.view.physicalSize = Size(width, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: PatientsPage(store: store, onOpen: onOpen),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  test('a summary row is parsed, null fields stay null', () {
    final p = PatientSummary.fromJson(summary(7, 'Nil', 'Su', alerts: false));
    expect(p.name, 'Nil Su');
    expect(p.lastGlucose, 120);
    expect(p.timeInRangePct, 80);
    expect(p.openAlerts, isNull);
    expect(p.diabetesLabel, 'Type 1');

    final hidden = PatientSummary.fromJson(summary(8, 'Ali', 'Veli', glucose: false));
    expect(hidden.lastGlucose, isNull);
    expect(hidden.hasStats, isFalse);
  });

  testWidgets('lists the patients with glucose, time in range and alerts',
      (tester) async {
    backend.rows = [
      summary(7, 'Nil', 'Su', lastGlucose: 245, tir: 55, tbr: 1, tar: 44,
          openAlerts: 2, attention: true),
      summary(8, 'Ali', 'Veli'),
      summary(9, 'Ece', 'Kaya', glucose: false, alerts: false),
    ];

    await pump(tester);

    expect(backend.requested.single.queryParameters['days'], '14');
    expect(find.text('Nil Su'), findsOneWidget);
    expect(find.text('245 mg/dL', findRichText: true), findsOneWidget);
    expect(find.text('55 %'), findsOneWidget);
    expect(find.text('2 open'), findsOneWidget);
    expect(find.text('Needs attention'), findsOneWidget);
    expect(find.text('Glucose not shared'), findsOneWidget);
    expect(find.text('2 h ago'), findsNWidgets(2));
    // Stat cards: 3 patients, 1 needs attention, 2 open alerts, average TIR of
    // the two with data: (55 + 80) / 2 = 67.5 -> 68 %.
    expect(find.text('Need attention'), findsOneWidget);
    expect(find.text('68 %'), findsOneWidget);
  });

  testWidgets('choosing another period reloads', (tester) async {
    backend.rows = [summary(8, 'Ali', 'Veli')];
    await pump(tester);

    await tester.tap(find.text('30 days'));
    await tester.pumpAndSettle();

    expect(backend.requested.map((u) => u.queryParameters['days']),
        ['14', '30']);
    expect(find.text('Average time in range (30 days)'), findsOneWidget);
  });

  testWidgets('search filters by name', (tester) async {
    backend.rows = [summary(7, 'Nil', 'Su'), summary(8, 'Ali', 'Veli')];
    await pump(tester);

    await tester.enterText(find.byType(TextField), 'ali');
    await tester.pumpAndSettle();

    expect(find.text('Ali Veli'), findsOneWidget);
    expect(find.text('Nil Su'), findsNothing);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No patient matches your search.'), findsOneWidget);
  });

  testWidgets('no patients explains how they are added', (tester) async {
    await pump(tester);

    expect(find.text('No patients yet'), findsOneWidget);
  });

  testWidgets('an error offers to try again', (tester) async {
    backend.status = 500;
    await pump(tester);

    expect(find.text('Could not load your patients'), findsOneWidget);

    backend.status = 200;
    backend.rows = [summary(8, 'Ali', 'Veli')];
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.text('Ali Veli'), findsOneWidget);
  });

  testWidgets('a row opens the patient', (tester) async {
    backend.rows = [summary(8, 'Ali', 'Veli')];
    PatientSummary? opened;
    await pump(tester, onOpen: (p) => opened = p);

    await tester.tap(find.text('Ali Veli'));

    expect(opened?.id, 8);
  });

  testWidgets('a narrow window shows the rows as cards', (tester) async {
    backend.rows = [summary(7, 'Nil', 'Su', openAlerts: 1)];
    await pump(tester, width: 600);

    expect(find.text('PATIENT'), findsNothing); // no table header
    expect(find.text('Nil Su'), findsOneWidget);
    expect(find.text('1 open'), findsOneWidget);
  });

  test('timeAgo', () {
    final now = DateTime(2026, 12, 4, 12);
    expect(timeAgo(now.subtract(const Duration(seconds: 20)), now: now), 'just now');
    expect(timeAgo(now.subtract(const Duration(minutes: 25)), now: now), '25 min ago');
    expect(timeAgo(now.subtract(const Duration(hours: 3)), now: now), '3 h ago');
    expect(timeAgo(now.subtract(const Duration(days: 1)), now: now), '1 day ago');
    expect(timeAgo(DateTime(2026, 11, 2, 9), now: now), '02.11.2026');
  });
  testWidgets('the range bar is drawn 8 px tall in its colours',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 200,
          child: RangeBar(below: 10, inRange: 70, above: 20),
        ),
      ),
    ));

    final boxes = tester
        .widgetList<ColoredBox>(find.descendant(
            of: find.byType(RangeBar), matching: find.byType(ColoredBox)))
        .toList();
    expect(boxes.map((b) => b.color), [
      GlucoseColors.below,
      GlucoseColors.inRange,
      GlucoseColors.above,
    ]);
    for (final box in find
        .descendant(of: find.byType(RangeBar), matching: find.byType(ColoredBox))
        .evaluate()) {
      expect(tester.getSize(find.byWidget(box.widget)).height, 8);
    }
  });
}
