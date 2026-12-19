import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/data/insulin_store.dart';
import 'package:gradia/data/log_store.dart';
import 'package:gradia/data/offline_queue.dart';
import 'package:gradia/screens/insulin_entry_screen.dart';
import 'package:gradia/screens/insulin_history_screen.dart';
import 'package:gradia/services/api_client.dart';
import 'package:gradia/services/auth_service.dart';
import 'package:gradia/services/token_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Test-only stand-in for /patients/7/insulin-logs (InsulinLogController):
/// GET lists, POST saves (missing insulinType becomes OTHER), DELETE removes.
class FakeBackend {
  final requests = <http.Request>[];

  /// InsulinLogResponse JSON, newest first.
  final logs = <Map<String, dynamic>>[];

  var _nextId = 100;

  late final client = MockClient((request) async {
    requests.add(request);
    final path = request.url.path;

    if (path == '/api/v1/patients/7/insulin-logs') {
      if (request.method == 'GET') {
        return _json(200, {
          'items': logs,
          'page': 0,
          'size': 200,
          'totalItems': logs.length,
          'totalPages': 1,
        });
      }
      if (request.method == 'POST') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final saved = {
          'id': _nextId++,
          'patientId': 7,
          'doseUnits': body['doseUnits'],
          'insulinType': body['insulinType'] ?? 'OTHER',
          'deliveryMethod': body['deliveryMethod'] ?? 'OTHER',
          'productName': body['productName'],
          'administeredAt': body['administeredAt'],
          'source': 'MANUAL',
        };
        logs.insert(0, saved);
        return _json(201, saved);
      }
    }

    final one =
        RegExp(r'^/api/v1/patients/7/insulin-logs/(\d+)$').firstMatch(path);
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

Map<String, dynamic> log(
  int id, {
  required num units,
  String type = 'RAPID',
  String delivery = 'PEN',
  String? productName,
  DateTime? at,
}) =>
    {
      'id': id,
      'patientId': 7,
      'doseUnits': units,
      'insulinType': type,
      'deliveryMethod': delivery,
      'productName': productName,
      'administeredAt':
          (at ?? DateTime.now().subtract(Duration(hours: id))).toUtc()
              .toIso8601String(),
      'source': 'MANUAL',
    };

void main() {
  late FakeBackend backend;
  late ApiClient api;
  late LogStore<InsulinRecord> store;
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
    api = ApiClient(httpClient: backend.client);
    queue = OfflineQueue(api: api);
    store = LogStore<InsulinRecord>(
      resource: 'insulin-logs',
      fromJson: InsulinRecord.fromJson,
      api: api,
      queue: queue,
    );
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  void bigScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  group('InsulinRecord', () {
    test('reads the medication name and delivery method', () {
      final r = InsulinRecord.fromJson(
          log(1, units: 500, type: 'OTHER', delivery: 'OTHER',
              productName: 'Metformin'));

      expect(r.type, 'Other');
      expect(r.deliveryMethod, 'Other');
      expect(r.displayName, 'Metformin');
      expect(r.typeLabel, 'Metformin');
    });

    test('without a name it falls back to the insulin type', () {
      final r = InsulinRecord.fromJson(log(1, units: 6));

      expect(r.displayName, 'Rapid-acting insulin');
      expect(r.typeLabel, 'Rapid-acting');
      expect(r.deliveryMethod, 'Pen');
    });

    test('a named insulin keeps its type in reports', () {
      final r = InsulinRecord.fromJson(
          log(1, units: 6, productName: 'NovoRapid'));

      expect(r.typeLabel, 'Rapid-acting \u00b7 NovoRapid');
    });
  });

  group('entry: "Other" asks for the medication name', () {
    Future<void> open(WidgetTester tester) async {
      bigScreen(tester);
      await tester.pumpWidget(
        MaterialApp(home: InsulinEntryScreen(store: store)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the name field shows only for "Other"', (tester) async {
      await open(tester);
      expect(find.byKey(const Key('insulinProductNameField')), findsNothing);

      await tester.tap(find.text('Other').first);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('insulinProductNameField')), findsOneWidget);
    });

    testWidgets('it cannot be saved without a name', (tester) async {
      await open(tester);
      await tester.enterText(find.byType(TextField).first, '2');
      await tester.tap(find.text('Other').first);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Insulin Record'));
      await settle(tester);

      expect(find.text('Please enter the name of the medication you use.'),
          findsOneWidget);
      expect(backend.requests, isEmpty);
    });

    testWidgets('the name is sent as productName with type OTHER',
        (tester) async {
      await open(tester);
      await tester.enterText(find.byType(TextField).first, '2');
      await tester.tap(find.text('Other').first);
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const Key('insulinProductNameField')), '  Metformin ');

      await tester.tap(find.text('Save Insulin Record'));
      await settle(tester);

      final body = jsonDecode(backend.requests.single.body)
          as Map<String, dynamic>;
      expect(body['insulinType'], 'OTHER');
      expect(body['productName'], 'Metformin');
      expect(store.value.single.displayName, 'Metformin');
    });

    testWidgets('an insulin type sends no productName', (tester) async {
      await open(tester);
      await tester.enterText(find.byType(TextField).first, '6');

      await tester.tap(find.text('Save Insulin Record'));
      await settle(tester);

      final body = jsonDecode(backend.requests.single.body)
          as Map<String, dynamic>;
      expect(body['insulinType'], 'RAPID');
      expect(body.containsKey('productName'), isFalse);
    });
  });

  group('history', () {
    Future<void> open(WidgetTester tester) async {
      bigScreen(tester);
      await tester.pumpWidget(
        MaterialApp(home: InsulinHistoryScreen(store: store, queue: queue)),
      );
      await settle(tester);
    }

    testWidgets('lists every dose of the last 14 days, not only the latest',
        (tester) async {
      backend.logs.addAll([
        log(1, units: 6),
        log(2, units: 500, type: 'OTHER', delivery: 'OTHER',
            productName: 'Metformin'),
        log(3, units: 20, type: 'LONG',
            at: DateTime.now().subtract(const Duration(days: 3))),
      ]);

      await open(tester);

      expect(find.text('Rapid-acting insulin'), findsOneWidget);
      expect(find.text('Metformin'), findsOneWidget);
      expect(find.text('Long-acting insulin'), findsOneWidget);
      expect(find.text('3 doses'), findsOneWidget);
      expect(backend.requests.single.method, 'GET');
    });

    testWidgets('a saved dose shows up in the list', (tester) async {
      await open(tester);
      expect(find.text('No insulin doses in the last 14 days.'),
          findsOneWidget);

      await tester.tap(find.text('Add dose'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '8');
      await tester.tap(find.text('Save Insulin Record'));
      await settle(tester);

      expect(find.text('Insulin History'), findsOneWidget);
      expect(find.text('Rapid-acting insulin'), findsOneWidget);
      expect(find.text('8 units'), findsWidgets);
    });

    testWidgets('a dose can be deleted', (tester) async {
      backend.logs.add(log(1, units: 6));
      await open(tester);

      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await settle(tester);

      expect(backend.requests.last.method, 'DELETE');
      expect(backend.requests.last.url.path,
          '/api/v1/patients/7/insulin-logs/1');
      expect(find.text('Rapid-acting insulin'), findsNothing);
      expect(find.text('Dose deleted.'), findsOneWidget);
    });

    testWidgets('doses waiting to be sent are mentioned', (tester) async {
      final offline = ApiClient(
        httpClient: MockClient((_) => throw http.ClientException('offline')),
      );
      final offlineStore = LogStore<InsulinRecord>(
        resource: 'insulin-logs',
        fromJson: InsulinRecord.fromJson,
        api: offline,
        queue: queue,
      );
      await offlineStore.create({
        'doseUnits': 4,
        'insulinType': 'RAPID',
        'administeredAt': DateTime.now().toUtc().toIso8601String(),
        'clientUuid': 'uuid-1',
      });

      await open(tester);

      expect(
        find.text('1 dose saved without internet will appear here once it '
            'is sent.'),
        findsOneWidget,
      );
    });
  });
}
