import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/data/activity_store.dart';
import 'package:gradia/data/log_store.dart';
import 'package:gradia/data/offline_queue.dart';
import 'package:gradia/screens/activity_entry_screen.dart';
import 'package:gradia/screens/activity_history_screen.dart';
import 'package:gradia/services/api_client.dart';
import 'package:gradia/services/auth_service.dart';
import 'package:gradia/services/token_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Test-only stand-in for /patients/7/activity-logs (ActivityLogController):
/// GET lists, DELETE removes.
class FakeBackend {
  final requests = <http.Request>[];

  /// ActivityLogResponse JSON, newest first.
  final logs = <Map<String, dynamic>>[];

  late final client = MockClient((request) async {
    requests.add(request);
    final path = request.url.path;

    if (path == '/api/v1/patients/7/activity-logs' && request.method == 'GET') {
      return _json(200, {
        'items': logs,
        'page': 0,
        'size': 200,
        'totalItems': logs.length,
        'totalPages': 1,
      });
    }

    final one =
        RegExp(r'^/api/v1/patients/7/activity-logs/(\d+)$').firstMatch(path);
    if (one != null && request.method == 'DELETE') {
      final id = int.parse(one.group(1)!);
      logs.removeWhere((l) => l['id'] == id);
      return http.Response('', 204);
    }

    return _json(404, {'detail': 'Not found'});
  });

  static http.Response _json(int status, Object body) => http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json'},
      );
}

Map<String, dynamic> log(int id, String type, num? minutes, DateTime at) => {
      'id': id,
      'patientId': 7,
      'activityType': type,
      'startedAt': at.toUtc().toIso8601String(),
      'durationMinutes': minutes,
      'source': 'MANUAL',
    };

void main() {
  late FakeBackend backend;
  late LogStore<ActivityRecord> store;
  late OfflineQueue queue;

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
    final api = ApiClient(httpClient: backend.client);
    queue = OfflineQueue(api: api);
    store = LogStore<ActivityRecord>(
      resource: 'activity-logs',
      fromJson: ActivityRecord.fromJson,
      api: api,
      queue: queue,
    );
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: ActivityHistoryScreen(store: store, queue: queue),
    ));
    await settle(tester);
  }

  test('activityLabel capitalises the free-text type', () {
    expect(activityLabel('walking'), 'Walking');
    expect(activityLabel('Cycling'), 'Cycling');
    expect(activityLabel(''), '');
  });

  testWidgets('lists the activity of the last 14 days with totals',
      (tester) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 0, 5);
    backend.logs.addAll([
      log(3, 'walking', 30, today),
      log(2, 'cycling', 45, today.subtract(const Duration(days: 2))),
      log(1, 'yoga', null, today.subtract(const Duration(days: 5))),
    ]);

    await open(tester);

    expect(find.text('Activity History'), findsOneWidget);
    expect(find.text('Walking'), findsOneWidget);
    expect(find.text('Cycling'), findsOneWidget);
    expect(find.text('Yoga'), findsOneWidget);
    // Today 30 min; 14 days 30 + 45 (no duration counts as 0).
    expect(find.text('30 min'), findsNWidgets(2));
    expect(find.text('75 min'), findsOneWidget);
    expect(find.text('\u2014'), findsOneWidget);
  });

  testWidgets('an entry is deleted after confirming', (tester) async {
    backend.logs.add(log(5, 'walking', 40, DateTime.now()));
    await open(tester);

    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete this activity?'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await settle(tester);

    expect(backend.requests.last.method, 'DELETE');
    expect(backend.requests.last.url.path, '/api/v1/patients/7/activity-logs/5');
    expect(find.text('Walking'), findsNothing);
    expect(find.text('No activity in the last 14 days.'), findsOneWidget);
  });

  testWidgets('Add activity opens the entry form', (tester) async {
    await open(tester);

    expect(find.text('No activity in the last 14 days.'), findsOneWidget);
    await tester.tap(find.text('Add activity'));
    await tester.pumpAndSettle();

    expect(find.byType(ActivityEntryScreen), findsOneWidget);
  });
}
