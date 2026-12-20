import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/data/alert_store.dart';
import 'package:gradia/data/glucose_store.dart';
import 'package:gradia/data/glucose_targets.dart';
import 'package:gradia/data/log_store.dart';
import 'package:gradia/data/offline_queue.dart';
import 'package:gradia/screens/glucose_entry_screen.dart';
import 'package:gradia/services/api_client.dart';
import 'package:gradia/services/auth_service.dart';
import 'package:gradia/services/token_storage.dart';
import 'package:gradia/widgets/glucose_alert_sheet.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final posts = <Map<String, dynamic>>[];
  final puts = <Map<String, dynamic>>[];
  var overview = <String, dynamic>{'targetMinMgdl': 80, 'targetMaxMgdl': 160};
  var overviewStatus = 200;

  final client = MockClient((request) async {
    final path = request.url.path;
    if (path == '/api/v1/patients/7/overview') {
      return http.Response(jsonEncode(overview), overviewStatus,
          headers: {'content-type': 'application/json'});
    }
    if (path.startsWith('/api/v1/patients/7/glucose-logs')) {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      (request.method == 'POST' ? posts : puts).add(body);
      return http.Response(
        jsonEncode({
          'id': 900,
          'patientId': 7,
          ...body,
          'source': 'MANUAL',
          'createdAt': DateTime.now().toUtc().toIso8601String(),
        }),
        request.method == 'POST' ? 201 : 200,
        headers: {'content-type': 'application/json'},
      );
    }
    // No alert for these readings.
    return http.Response(jsonEncode({'items': [], 'totalElements': 0}), 200,
        headers: {'content-type': 'application/json'});
  });

  late LogStore<GlucoseRecord> store;
  late AlertStore alerts;

  setUp(() async {
    posts.clear();
    puts.clear();
    overview = {'targetMinMgdl': 80, 'targetMaxMgdl': 160};
    overviewStatus = 200;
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
    final api = ApiClient(httpClient: client);
    store = LogStore<GlucoseRecord>(
      resource: 'glucose-logs',
      fromJson: GlucoseRecord.fromJson,
      api: api,
      queue: OfflineQueue(api: api),
    );
    alerts = AlertStore(api: api);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
    }
  }

  Future<void> open(WidgetTester tester, {GlucoseRecord? existing}) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: GlucoseEntryScreen(existing: existing, store: store, alerts: alerts),
    ));
    await tester.pumpAndSettle();
  }

  group('when the reading was taken', () {
    testWidgets('a new reading has no context until the patient chooses one',
        (tester) async {
      await open(tester);

      expect(find.text('When did you measure?'), findsOneWidget);
      expect(find.text('Fasting'), findsNothing);

      await tester.enterText(find.byType(TextField).first, '158');
      await tester.tap(find.text('Save Measurement'));
      await settle(tester);

      expect(posts, isEmpty);
      expect(find.text('Choose when you measured.'), findsOneWidget);
      expect(find.byType(GlucoseEntryScreen), findsOneWidget);

      await tester.tap(find.byKey(const Key('glucoseContext')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('After meal').last);
      await tester.pumpAndSettle();
      expect(find.text('Choose when you measured.'), findsNothing);

      await tester.tap(find.text('Save Measurement'));
      await settle(tester);

      expect(posts.single['mealContext'], 'AFTER_MEAL');
      expect(posts.single['glucoseValue'], 158);
    });

    testWidgets('editing a reading keeps its context', (tester) async {
      await open(
        tester,
        existing: GlucoseRecord(
          id: 900,
          value: 120,
          dateTime: DateTime.now().subtract(const Duration(hours: 1)),
          measurementTime: 'Bedtime',
        ),
      );

      expect(find.text('Bedtime'), findsOneWidget);
      await tester.tap(find.text('Save Changes'));
      await settle(tester);

      expect(puts.single['mealContext'], 'BEDTIME');
    });
  });

  group('status of a reading', () {
    test('bounds follow the alerts', () {
      GlucoseReadingStatus s(num v) => glucoseReadingStatus(v);
      expect(s(54), GlucoseReadingStatus.veryLow);
      expect(s(55), GlucoseReadingStatus.low);
      expect(s(70), GlucoseReadingStatus.low);
      expect(s(71), GlucoseReadingStatus.inRange);
      expect(s(179), GlucoseReadingStatus.inRange);
      expect(s(180), GlucoseReadingStatus.high);
      expect(s(249), GlucoseReadingStatus.high);
      expect(s(250), GlucoseReadingStatus.veryHigh);

      // With the default range a reading is "In range" exactly when it raises
      // no alert.
      for (var v = 20; v <= 400; v++) {
        expect(s(v) == GlucoseReadingStatus.inRange, defaultAlertTypeFor(v) == null,
            reason: '$v mg/dL');
      }
    });

    test("the patient's own target range is used", () async {
      final targets = GlucoseTargetStore(api: ApiClient(httpClient: client));
      expect(targets.statusOf(170), GlucoseReadingStatus.inRange);

      await targets.load(7);

      expect(targets.min, 80);
      expect(targets.max, 160);
      expect(targets.statusOf(170), GlucoseReadingStatus.high);
      expect(targets.statusOf(75), GlucoseReadingStatus.low);
    });

    test('without the overview the default range stays', () async {
      overviewStatus = 404;
      final targets = GlucoseTargetStore(api: ApiClient(httpClient: client));

      await targets.load(7);

      expect((targets.min, targets.max), (70, 180));
    });

    test('labels and colours', () {
      expect(glucoseStatusLabel(GlucoseReadingStatus.low), 'Low');
      expect(glucoseReadingStatusColor(GlucoseReadingStatus.veryLow),
          glucoseReadingStatusColor(GlucoseReadingStatus.veryHigh));
      expect(glucoseReadingStatusColor(GlucoseReadingStatus.inRange),
          isNot(glucoseReadingStatusColor(GlucoseReadingStatus.low)));
    });
  });
}
