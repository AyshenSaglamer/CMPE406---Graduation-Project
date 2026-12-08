import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/data/alert_store.dart';
import 'package:gradia/data/care_patients_store.dart';
import 'package:gradia/data/glucose_store.dart';
import 'package:gradia/data/health_report.dart';
import 'package:gradia/data/patient_detail_store.dart';
import 'package:gradia/data/recommendation_store.dart';
import 'package:gradia/services/api_client.dart';
import 'package:gradia/services/token_storage.dart';
import 'package:gradia/web/pages/alerts_page.dart';
import 'package:gradia/web/pages/patient_detail_page.dart';
import 'package:gradia/web/pages/reports_page.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final now = DateTime.now();
String ago(Duration d) => now.subtract(d).toUtc().toIso8601String();

Map<String, dynamic> alertJson(int id, int patientId, String type,
        String severity, int value, String status, Duration age) =>
    {
      'id': id, 'patientId': patientId, 'alertType': type,
      'severity': severity, 'glucoseLogId': id, 'valueMgdl': value,
      'message': '$type $value', 'status': status, 'triggeredAt': ago(age),
    };

/// Two patients: Nil (7) shares everything but activity, Ali (8) only glucose.
class FakeBackend {
  final alerts = <Map<String, dynamic>>[
    {
      'patientId': 7, 'patientFirstName': 'Nil', 'patientLastName': 'Su',
      'alert': alertJson(41, 7, 'URGENT_LOW', 'CRITICAL', 48, 'OPEN', const Duration(hours: 1)),
    },
    {
      'patientId': 8, 'patientFirstName': 'Ali', 'patientLastName': 'Can',
      'alert': alertJson(42, 8, 'HIGH', 'WARNING', 260, 'ACKNOWLEDGED', const Duration(days: 1)),
    },
    {
      'patientId': 7, 'patientFirstName': 'Nil', 'patientLastName': 'Su',
      'alert': alertJson(43, 7, 'LOW', 'WARNING', 65, 'RESOLVED', const Duration(days: 3)),
    },
  ];
  final requests = <String>[];
  final patches = <String, String>{};

  Map<String, dynamic> member(int id, String first, String last, {bool all = true}) => {
        'patientId': id, 'firstName': first, 'lastName': last,
        'canViewGlucose': true, 'canViewMeals': all, 'canViewMedications': all,
        'canViewActivity': false, 'canViewReports': all, 'canReceiveAlerts': true,
        'managed': false,
      };

  late final client = MockClient((request) async {
    final path = request.url.path.replaceFirst('/api/v1', '');
    requests.add('${request.method} ${request.url.path.replaceFirst('/api/v1', '')}'
        '${request.url.query.isEmpty ? '' : '?${request.url.query}'}');
    if (request.method == 'PATCH') {
      final status = (jsonDecode(request.body) as Map)['status'] as String;
      patches[path] = status;
      final id = int.parse(path.split('/').last);
      final item = alerts.firstWhere((a) => (a['alert'] as Map)['id'] == id);
      return _json(200, {...item['alert'] as Map<String, dynamic>, 'status': status});
    }
    switch (path) {
      case '/care-team/alerts':
        final status = request.url.queryParameters['status'];
        final items = alerts
            .where((a) => status == null || (a['alert'] as Map)['status'] == status)
            .toList();
        return _page(items);
      case '/care-team/patients':
        return _json(200, [member(8, 'Ali', 'Can', all: false), member(7, 'Nil', 'Su')]);
      case '/patients/7/overview':
      case '/patients/8/overview':
        return _json(200, {'targetMinMgdl': 70, 'targetMaxMgdl': 180});
      case '/patients/7/alerts':
        return _page([for (final a in alerts) if (a['patientId'] == 7) a['alert'] as Map<String, dynamic>]);
      case '/patients/7/recommendations':
      case '/patients/7/glucose-logs':
      case '/patients/7/meal-logs':
      case '/patients/7/insulin-logs':
        return _page([]);
    }
    return _json(404, {'status': 404, 'detail': 'Not found'});
  });

  static http.Response _page(List<Map<String, dynamic>> items) => _json(200,
      {'items': items, 'page': 0, 'size': 200, 'totalElements': items.length, 'totalPages': 1});

  static http.Response _json(int status, Object body) => http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        status,
        headers: {'content-type': 'application/json'},
      );
}

void main() {
  late FakeBackend backend;
  late ApiClient api;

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
    backend = FakeBackend();
    api = ApiClient(httpClient: backend.client);
  });

  Future<void> pump(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: page)),
    ));
    await tester.pumpAndSettle();
  }

  Widget alertsSection() => AlertsSection(
        alertStore: AlertStore(api: api),
        detailStore: PatientDetailStore(api: api),
        notesStore: RecommendationStore(api: api),
      );

  group('Alerts page', () {
    testWidgets('lists the open alerts of every patient first', (tester) async {
      await pump(tester, alertsSection());

      expect(backend.requests.first, contains('/care-team/alerts'));
      expect(backend.requests.first, contains('status=OPEN'));
      expect(find.text('Open alerts'), findsOneWidget);
      expect(find.text('Nil Su'), findsOneWidget);
      expect(find.text('Urgent low · 48 mg/dL'), findsOneWidget);
      expect(find.text('1 alert · 1 urgent'), findsOneWidget);
      expect(find.text('Ali Can'), findsNothing);
    });

    testWidgets('Seen and All show the other statuses', (tester) async {
      await pump(tester, alertsSection());

      await tester.tap(find.text('Seen'));
      await tester.pumpAndSettle();
      expect(backend.requests.last, contains('status=ACKNOWLEDGED'));
      expect(find.text('High · 260 mg/dL'), findsOneWidget);
      expect(find.text('Mark seen'), findsNothing);
      expect(find.text('Resolve'), findsOneWidget);

      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(backend.requests.last, isNot(contains('status=')));
      expect(find.text('Low · 65 mg/dL'), findsOneWidget);
      // A resolved alert has no actions; open and seen have Resolve.
      expect(find.text('Resolve'), findsNWidgets(2));
    });

    testWidgets('marking seen updates the row in place', (tester) async {
      await pump(tester, alertsSection());

      await tester.tap(find.text('Mark seen'));
      await tester.pumpAndSettle();

      expect(backend.patches['/patients/7/alerts/41'], 'ACKNOWLEDGED');
      expect(find.text('Urgent low · 48 mg/dL'), findsOneWidget);
      expect(find.text('Mark seen'), findsNothing);
      expect(find.textContaining('Seen'), findsWidgets);
    });

    testWidgets('the patient name opens their page, and back returns',
        (tester) async {
      await pump(tester, alertsSection());

      await tester.tap(find.text('Nil Su'));
      await tester.pumpAndSettle();
      expect(find.byType(PatientDetailPage), findsOneWidget);
      expect(find.text('All alerts'), findsOneWidget);

      await tester.tap(find.text('All alerts'));
      await tester.pumpAndSettle();
      expect(find.byType(PatientDetailPage), findsNothing);
      expect(find.text('Open alerts'), findsOneWidget);
    });

    testWidgets('no open alerts says so', (tester) async {
      backend.alerts.removeAt(0);
      await pump(tester, alertsSection());

      expect(find.text('No open alerts. All your patients are fine.'),
          findsOneWidget);
    });
  });

  group('Reports page', () {
    final loads = <String>[];
    final downloads = <(String, String, int)>[];

    setUp(() {
      loads.clear();
      downloads.clear();
    });

    Future<HealthReport> fakeReport(CarePatient p, DateTime from, DateTime to) async {
      loads.add('${p.id} ${formatReportDay(from)}-${formatReportDay(to)}');
      return HealthReport(
        from: from,
        to: to,
        patientName: p.name,
        glucose: p.id == 7
            ? [
                GlucoseRecord(id: 1, value: 100, dateTime: to, measurementTime: 'Fasting'),
                GlucoseRecord(id: 2, value: 200, dateTime: to, measurementTime: 'Other'),
              ]
            : [],
        insulin: const [],
        meals: const [],
        activities: const [],
        notShared: [
          if (!p.canViewMeals) 'Meals',
          if (!p.canViewActivity) 'Activity',
        ],
      );
    }

    Widget reports() => ReportsPage(
          patientsStore: CarePatientsStore(api: api),
          loadReport: fakeReport,
          download: (Uint8List bytes, String name, String mime) async =>
              downloads.add((name, mime, bytes.length)),
          today: DateTime(2026, 12, 4),
        );

    testWidgets('patients sorted by name; the first one\'s 14 days load',
        (tester) async {
      await pump(tester, reports());

      // Ali Can before Nil Su; Ali shares no meals.
      expect(loads, ['8 21.11.2026-04.12.2026']);
      expect(find.text('Ali Can · 21.11.2026 – 04.12.2026'), findsOneWidget);
      expect(find.textContaining('Not shared with you: Meals, Activity'),
          findsOneWidget);
      // Nothing logged: no download.
      expect(find.textContaining('Nothing was logged'), findsOneWidget);
      final pdf = find.widgetWithText(FilledButton, 'Download PDF');
      expect(tester.widget<FilledButton>(pdf).onPressed, isNull);
    });

    testWidgets('another patient and period, then PDF and CSV download',
        (tester) async {
      await pump(tester, reports());

      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nil Su').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('30 days'));
      await tester.pumpAndSettle();

      expect(loads.last, '7 05.11.2026-04.12.2026');
      expect(find.text('150 mg/dL'), findsOneWidget);
      expect(find.text('50 %'), findsOneWidget);
      // Nil does not share activity: its tile says so instead of "0".
      expect(find.text('Not shared'), findsOneWidget);

      await tester.tap(find.text('Download CSV'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Download PDF'));
        await tester.pump();
        await Future<void>.delayed(const Duration(seconds: 2));
      });
      await tester.pumpAndSettle();

      expect(downloads.map((d) => (d.$1, d.$2)), [
        ('nil-su-diamate-report-2026-11-05_2026-12-04.csv', 'text/csv'),
        ('nil-su-diamate-report-2026-11-05_2026-12-04.pdf', 'application/pdf'),
      ]);
      expect(downloads.every((d) => d.$3 > 0), isTrue);
    });

    testWidgets('no patients yet explains how they are added', (tester) async {
      final empty = ApiClient(
        httpClient: MockClient((_) async => http.Response('[]', 200,
            headers: {'content-type': 'application/json'})),
      );
      await pump(
        tester,
        ReportsPage(patientsStore: CarePatientsStore(api: empty), loadReport: fakeReport),
      );

      expect(find.textContaining('No patients share their data'), findsOneWidget);
      expect(loads, isEmpty);
    });
  });
}
