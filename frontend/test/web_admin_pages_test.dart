import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/data/admin_store.dart';
import 'package:gradia/services/api_client.dart';
import 'package:gradia/services/token_storage.dart';
import 'package:gradia/web/pages/admin/audit_log_page.dart';
import 'package:gradia/web/pages/admin/doctors_page.dart';
import 'package:gradia/web/pages/admin/food_catalog_page.dart';
import 'package:gradia/web/pages/admin/system_page.dart';
import 'package:gradia/web/pages/admin/users_page.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> userJson(int id, String first, String last, String role,
        {bool active = true}) =>
    {
      'id': id, 'firstName': first, 'lastName': last,
      'email': '${first.toLowerCase()}@example.com', 'role': role,
      'active': active, 'demo': false,
      'createdAt': '2026-11-01T09:00:00Z', 'lastLoginAt': null,
    };

Map<String, dynamic> foodJson(int id, String name, String display,
        {num? kcal, num? carbs, bool verified = false}) =>
    {
      'id': id, 'name': name, 'displayName': display, 'kcalPer100g': kcal,
      'carbsGPer100g': carbs, 'proteinGPer100g': 5.5, 'fatGPer100g': 7,
      'defaultServingG': 150, 'nutritionSource': 'admin',
      'verified': verified, 'researchClassId': null,
      'createdAt': '2026-11-01T09:00:00Z',
    };

/// A tiny admin backend: users, foods, audit rows and the system status.
class FakeAdminBackend {
  final users = <Map<String, dynamic>>[
    userJson(1, 'Ada', 'Admin', 'ADMIN'),
    userJson(2, 'Elif', 'Demir', 'CLINICIAN'),
    userJson(3, 'Nil', 'Su', 'PATIENT'),
    userJson(4, 'Can', 'Kaya', 'CAREGIVER', active: false),
  ];
  final foods = <Map<String, dynamic>>[
    foodJson(10, 'menemen', 'Menemen', kcal: 120, carbs: 6, verified: true),
    foodJson(11, 'apple_pie', 'Apple pie', kcal: 237, carbs: 34),
    foodJson(12, 'baklava', 'Baklava')
      ..['nutritionSource'] =
          'rough_estimate_general_knowledge_verify_before_use',
  ];
  final requests = <String>[];
  final bodies = <String, Map<String, dynamic>>{};
  int? failWith;
  Map<String, dynamic> failBody = const {};

  late final client = MockClient((request) async {
    final path = request.url.path.replaceFirst('/api/v1', '');
    final q = request.url.queryParameters;
    requests.add('${request.method} $path'
        '${request.url.query.isEmpty ? '' : '?${request.url.query}'}');
    if (request.body.isNotEmpty) {
      bodies['${request.method} $path'] =
          jsonDecode(request.body) as Map<String, dynamic>;
    }
    if (failWith != null && request.method != 'GET') {
      return _json(failWith!, failBody);
    }

    if (request.method == 'GET' && path == '/admin/users') {
      final text = q['q']?.toLowerCase();
      return _page([
        for (final u in users)
          if ((q['role'] == null || u['role'] == q['role']) &&
              (q['active'] == null || '${u['active']}' == q['active']) &&
              (text == null ||
                  '${u['firstName']} ${u['lastName']} ${u['email']}'
                      .toLowerCase()
                      .contains(text)))
            u,
      ]);
    }
    if (request.method == 'POST' && path == '/admin/clinicians') {
      final b = bodies['POST $path']!;
      final created = userJson(9, b['firstName'] as String,
          b['lastName'] as String, 'CLINICIAN')
        ..['email'] = b['email'];
      users.add(created);
      return _json(201, created);
    }
    final status = RegExp(r'^/admin/users/(\d+)/status$').firstMatch(path);
    if (status != null) {
      final u = users.firstWhere((u) => u['id'] == int.parse(status[1]!));
      u['active'] = bodies['PATCH $path']!['active'];
      return _json(200, u);
    }

    if (request.method == 'GET' && path == '/admin/foods') {
      return _page([
        for (final f in foods)
          if (q['verified'] == null || '${f['verified']}' == q['verified']) f,
      ]);
    }
    if (request.method == 'POST' && path == '/admin/foods') {
      final created = {
        ...foodJson(20, '', ''),
        ...bodies['POST $path']!,
        'id': 20,
        'verified': false,
      };
      foods.add(created);
      return _json(201, created);
    }
    final food = RegExp(r'^/admin/foods/(\d+)(/verification)?$').firstMatch(path);
    if (food != null) {
      final f = foods.firstWhere((f) => f['id'] == int.parse(food[1]!));
      final body = bodies['${request.method} $path']!;
      if (food[2] != null) {
        f['verified'] = body['verified'];
      } else {
        final changed = body['kcalPer100g'] != f['kcalPer100g'] ||
            body['carbsGPer100g'] != f['carbsGPer100g'] ||
            body['proteinGPer100g'] != f['proteinGPer100g'] ||
            body['fatGPer100g'] != f['fatGPer100g'] ||
            body['defaultServingG'] != f['defaultServingG'];
        f.addAll(body);
        if (changed) f['verified'] = false;
      }
      return _json(200, f);
    }

    if (path == '/admin/audit-logs') {
      return _page([
        {
          'id': 70, 'at': '2026-12-06T10:15:00Z', 'userId': 1,
          'patientId': null, 'action': 'CLINICIAN_CREATED',
          'entityType': 'USER', 'entityId': '2', 'success': true,
          'details': null, 'ipAddress': '10.0.0.5', 'userAgent': 'test',
        },
        {
          'id': 69, 'at': '2026-12-06T10:00:00Z', 'userId': null,
          'patientId': null, 'action': 'LOGIN_FAILED', 'entityType': 'USER',
          'entityId': null, 'success': false,
          'details': {'reason': 'UNKNOWN_EMAIL'}, 'ipAddress': '10.0.0.9',
          'userAgent': 'test',
        },
      ]);
    }
    if (path == '/admin/system') {
      return _json(200, {
        'checkedAt': '2026-12-06T10:20:00Z',
        'users': {
          'total': 4, 'active': 3,
          'byRole': [
            {'role': 'PATIENT', 'total': 1, 'active': 1},
            {'role': 'CLINICIAN', 'total': 1, 'active': 1},
            {'role': 'CAREGIVER', 'total': 1, 'active': 0},
            {'role': 'ADMIN', 'total': 1, 'active': 1},
          ],
        },
        'foods': {'total': 3, 'verified': 1},
        'services': [
          {'name': 'backend', 'status': 'UP', 'responseTimeMs': null},
          {'name': 'database', 'status': 'UP', 'responseTimeMs': null},
          {'name': 'ai-service', 'status': 'UP', 'responseTimeMs': 42},
          {'name': 'food-vision', 'status': 'DOWN', 'responseTimeMs': null},
        ],
      });
    }
    return _json(404, {'status': 404, 'detail': 'Not found'});
  });

  static http.Response _page(List<Map<String, dynamic>> items) => _json(200, {
        'items': items, 'page': 0, 'size': 50,
        'totalElements': items.length, 'totalPages': items.isEmpty ? 0 : 1,
      });

  static http.Response _json(int status, Object body) => http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        status,
        headers: {'content-type': 'application/json'},
      );
}

void main() {
  late FakeAdminBackend backend;
  late AdminStore store;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await TokenStorage.save(
      token: 'token-1',
      expiresInSeconds: 3600,
      userJson: jsonEncode({
        'id': 1, 'firstName': 'Ada', 'lastName': 'Admin',
        'email': 'ada@example.com', 'role': 'ADMIN',
      }),
    );
    backend = FakeAdminBackend();
    store = AdminStore(api: ApiClient(httpClient: backend.client));
  });

  Future<void> pump(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(1600, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: page)),
    ));
    await tester.pumpAndSettle();
  }

  group('Doctors page', () {
    testWidgets('lists only doctors', (tester) async {
      await pump(tester, DoctorsPage(store: store));

      expect(backend.requests.first, contains('role=CLINICIAN'));
      expect(find.text('Elif Demir'), findsOneWidget);
      expect(find.text('Nil Su'), findsNothing);
      expect(find.text('1 doctor'), findsOneWidget);
    });

    testWidgets('adds a doctor and shows the temporary password once',
        (tester) async {
      await pump(tester, DoctorsPage(store: store));

      await tester.enterText(
          find.widgetWithText(TextFormField, 'First name'), 'Ayşe');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Last name'), 'Yıldız');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Email'), 'ayse@example.com');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Temporary password'),
          'Temp-pass-42');
      await tester.tap(find.text('Add doctor'));
      await tester.pumpAndSettle();

      expect(backend.bodies['POST /admin/clinicians'], {
        'firstName': 'Ayşe', 'lastName': 'Yıldız',
        'email': 'ayse@example.com', 'password': 'Temp-pass-42',
      });
      expect(find.textContaining('Temporary password: Temp-pass-42'),
          findsOneWidget);
      // The list is loaded again with the new doctor in it.
      expect(find.text('Ayşe Yıldız'), findsOneWidget);
      expect(find.text('2 doctors'), findsOneWidget);
    });

    testWidgets('empty fields are not sent', (tester) async {
      await pump(tester, DoctorsPage(store: store));

      await tester.tap(find.text('Add doctor'));
      await tester.pumpAndSettle();

      expect(find.text('First name is required'), findsOneWidget);
      expect(backend.bodies, isEmpty);
    });

    testWidgets('a taken email shows the backend message', (tester) async {
      backend.failWith = 409;
      backend.failBody = {'status': 409, 'detail': 'Email is already in use'};
      await pump(tester, DoctorsPage(store: store));

      await tester.enterText(
          find.widgetWithText(TextFormField, 'First name'), 'Elif');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Last name'), 'Demir');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Email'), 'elif@example.com');
      await tester.tap(find.text('Add doctor'));
      await tester.pumpAndSettle();

      expect(find.text('Email is already in use'), findsOneWidget);
    });

    test('temporary passwords are 12 characters and differ', () {
      final a = generateTemporaryPassword();
      expect(a.length, 12);
      expect(generateTemporaryPassword(), isNot(a));
    });
  });

  group('Users page', () {
    testWidgets('lists every account with role and status', (tester) async {
      await pump(tester, UsersPage(store: store));

      expect(find.text('4 accounts'), findsOneWidget);
      expect(find.text('Doctor'), findsOneWidget);
      expect(find.text('Caregiver'), findsOneWidget);
      expect(find.text('Disabled'), findsWidgets);
    });

    testWidgets('search and the status filter go to the backend',
        (tester) async {
      await pump(tester, UsersPage(store: store));

      await tester.enterText(find.byType(TextField).first, 'nil');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(backend.requests.last, contains('q=nil'));
      expect(find.text('Nil Su'), findsOneWidget);
      expect(find.text('Elif Demir'), findsNothing);

      await tester.enterText(find.byType(TextField).first, '');
      await tester.tap(find.descendant(
          of: find.byType(SegmentedButton<AccountFilter>),
          matching: find.text('Disabled')));
      await tester.pumpAndSettle();
      expect(backend.requests.last, contains('active=false'));
      expect(find.text('Can Kaya'), findsOneWidget);
      expect(find.text('Nil Su'), findsNothing);
    });

    testWidgets('disabling asks first, then updates the row', (tester) async {
      await pump(tester, UsersPage(store: store));

      await tester.tap(find.widgetWithText(TextButton, 'Disable').at(2));
      await tester.pumpAndSettle();
      expect(find.text('Disable Nil Su?'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Disable'));
      await tester.pumpAndSettle();

      expect(backend.bodies['PATCH /admin/users/3/status'], {'active': false});
      expect(find.text('Nil Su is disabled.'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Enable'), findsNWidgets(2));
    });

    testWidgets('cancel leaves the account alone', (tester) async {
      await pump(tester, UsersPage(store: store));

      await tester.tap(find.widgetWithText(TextButton, 'Disable').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(backend.bodies, isEmpty);
    });

    testWidgets('enabling needs no confirmation', (tester) async {
      await pump(tester, UsersPage(store: store));

      await tester.tap(find.widgetWithText(TextButton, 'Enable'));
      await tester.pumpAndSettle();

      expect(backend.bodies['PATCH /admin/users/4/status'], {'active': true});
      expect(find.widgetWithText(TextButton, 'Enable'), findsNothing);
    });
  });

  group('Food catalog page', () {
    testWidgets('lists foods with values and verified state', (tester) async {
      await pump(tester, FoodCatalogPage(store: store));

      expect(find.text('Menemen'), findsOneWidget);
      expect(find.text('apple_pie'), findsOneWidget);
      expect(find.text('237'), findsOneWidget);
      expect(find.text('Verified'), findsWidgets);
      expect(find.text('Not verified'), findsWidgets);
      expect(find.text('3 foods'), findsOneWidget);
    });

    testWidgets('a food without calories or carbs cannot be verified',
        (tester) async {
      await pump(tester, FoodCatalogPage(store: store));

      final buttons = tester
          .widgetList<TextButton>(find.widgetWithText(TextButton, 'Verify'))
          .toList();
      expect(buttons, hasLength(2));
      expect(buttons[0].onPressed, isNotNull); // apple pie
      expect(buttons[1].onPressed, isNull); // baklava
    });

    testWidgets('verify and unverify update the row', (tester) async {
      await pump(tester, FoodCatalogPage(store: store));

      await tester.tap(find.widgetWithText(TextButton, 'Verify').first);
      await tester.pumpAndSettle();
      expect(backend.bodies['PATCH /admin/foods/11/verification'],
          {'verified': true});
      expect(find.widgetWithText(TextButton, 'Unverify'), findsNWidgets(2));

      await tester.tap(find.widgetWithText(TextButton, 'Unverify').first);
      await tester.pumpAndSettle();
      expect(backend.bodies['PATCH /admin/foods/10/verification'],
          {'verified': false});
    });

    testWidgets('adds a food', (tester) async {
      await pump(tester, FoodCatalogPage(store: store));

      await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Machine name'), 'Lahmacun');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Display name'), 'Lahmacun');
      await tester.tap(find.widgetWithText(FilledButton, 'Add food').last);
      await tester.pumpAndSettle();
      expect(find.text('Only lower-case letters, digits and _'),
          findsOneWidget);

      await tester.enterText(
          find.widgetWithText(TextFormField, 'Machine name'), 'lahmacun');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Calories per 100 g'), '210,5');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Protein per 100 g (g)'), '9');
      await tester.tap(find.widgetWithText(FilledButton, 'Add food').last);
      await tester.pumpAndSettle();

      expect(backend.bodies['POST /admin/foods'], {
        'name': 'lahmacun', 'displayName': 'Lahmacun', 'kcalPer100g': 210.5,
        'carbsGPer100g': null, 'proteinGPer100g': 9.0, 'fatGPer100g': null,
        'defaultServingG': null, 'nutritionSource': null,
      });
      expect(find.text('Lahmacun'), findsOneWidget);
    });

    testWidgets('editing values of a verified food says it is unverified',
        (tester) async {
      await pump(tester, FoodCatalogPage(store: store));

      await tester.tap(find.widgetWithText(TextButton, 'Edit').first);
      await tester.pumpAndSettle();
      expect(find.text('Edit Menemen'), findsOneWidget);
      final name = tester.widget<TextFormField>(
          find.widgetWithText(TextFormField, 'Machine name'));
      expect(name.enabled, isFalse);

      expect(find.widgetWithText(TextFormField, '5.5'), findsOneWidget);
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Fat per 100 g (g)'), '8');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(backend.bodies['PUT /admin/foods/10']!['fatGPer100g'], 8);
      expect(backend.bodies['PUT /admin/foods/10']!['kcalPer100g'], 120);
      expect(find.text('Values changed, so Menemen is no longer verified.'),
          findsOneWidget);
    });
  });

  group('Audit log page', () {
    testWidgets('lists records with result and details', (tester) async {
      await pump(tester, AuditLogPage(store: store));

      expect(find.text('CLINICIAN_\u200BCREATED'), findsOneWidget);
      expect(find.text('USER #2'), findsOneWidget);
      expect(find.text('reason: UNKNOWN_EMAIL'), findsOneWidget);
      expect(find.text('Failed'), findsWidgets);
      expect(find.text('2 records'), findsOneWidget);
    });

    testWidgets('filters go to the backend', (tester) async {
      await pump(tester, AuditLogPage(store: store));

      await tester.enterText(find.widgetWithText(TextField, 'User id'), '7');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(backend.requests.last, contains('userId=7'));

      await tester.tap(find.descendant(
          of: find.byType(SegmentedButton<AuditResult>),
          matching: find.text('Failed')));
      await tester.pumpAndSettle();
      expect(backend.requests.last, contains('success=false'));
    });
  });

  group('System page', () {
    testWidgets('shows services, counts and roles', (tester) async {
      await pump(tester, SystemPage(store: store));

      expect(find.text('AI service'), findsOneWidget);
      expect(find.text('42 ms'), findsOneWidget);
      expect(find.text('Food vision service'), findsOneWidget);
      expect(find.text('1 down'), findsOneWidget);
      expect(find.text('3 active'), findsOneWidget);
      expect(find.text('1 verified'), findsOneWidget);
      expect(find.text('Caregiver'), findsOneWidget);
    });
  });

  testWidgets('every page fits a narrow window without overflow',
      (tester) async {
    for (final page in <Widget>[
      DoctorsPage(store: store),
      UsersPage(store: store),
      FoodCatalogPage(store: store),
      AuditLogPage(store: store),
      SystemPage(store: store),
    ]) {
      tester.view.physicalSize = const Size(820, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: page,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '${page.runtimeType}');
    }
  });
}
