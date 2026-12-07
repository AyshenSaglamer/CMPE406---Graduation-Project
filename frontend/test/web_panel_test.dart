import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/models/app_user.dart';
import 'package:gradia/models/user_role.dart';
import 'package:gradia/services/api_client.dart';
import 'package:gradia/services/auth_service.dart';
import 'package:gradia/services/token_storage.dart';
import 'package:gradia/web/panel_app.dart';
import 'package:gradia/web/panel_sections.dart';
import 'package:gradia/web/panel_shell.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// /auth/login and /auth/logout: one account per email, password "secret-pass".
class FakePanelBackend {
  final roles = <String, String>{
    'doctor@example.com': 'CLINICIAN',
    'admin@example.com': 'ADMIN',
    'patient@example.com': 'PATIENT',
    'caregiver@example.com': 'CAREGIVER',
  };
  final paths = <String>[];

  late final client = MockClient((request) async {
    paths.add(request.url.path);
    if (request.url.path == '/api/v1/auth/logout') {
      return http.Response('', 204);
    }
    if (request.url.path == '/api/v1/auth/login') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final role = roles[body['email']];
      if (role == null || body['password'] != 'secret-pass') {
        return _json(401, {'status': 401, 'detail': 'Invalid email or password'});
      }
      return _json(200, {
        'accessToken': 'token-1',
        'tokenType': 'Bearer',
        'expiresIn': 3600,
        'user': {
          'id': roles.keys.toList().indexOf(body['email'] as String) + 1,
          'firstName': 'Elif',
          'lastName': 'Demir',
          'email': body['email'],
          'role': role,
        },
      });
    }
    return _json(404, {'status': 404, 'detail': 'Not found'});
  });

  static http.Response _json(int status, Object body) => http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        status,
        headers: {'content-type': 'application/json'},
      );
}

void main() {
  late FakePanelBackend backend;
  late AuthService auth;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    backend = FakePanelBackend();
    auth = AuthService(ApiClient(httpClient: backend.client));
  });

  tearDown(() => ApiClient.onUnauthorized = null);

  void desktopWindow(WidgetTester tester, {double width = 1400}) {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> signIn(WidgetTester tester, String email,
      {String password = 'secret-pass'}) async {
    await tester.enterText(find.widgetWithText(TextField, 'Email'), email);
    await tester.enterText(find.widgetWithText(TextField, 'Password'), password);
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
  }

  group('panelSectionsFor', () {
    List<String> titles(UserRole role) =>
        panelSectionsFor(role).map((s) => s.title).toList();

    test('a doctor follows patients', () {
      expect(titles(UserRole.doctor), ['Patients', 'Alerts', 'Reports']);
    });

    test('an admin manages accounts and data, not patients', () {
      expect(titles(UserRole.admin),
          ['Doctors', 'Users', 'Food catalog', 'Audit log', 'System']);
    });

    test('patients and caregivers have no web panel', () {
      expect(titles(UserRole.patient), isEmpty);
      expect(titles(UserRole.caregiver), isEmpty);
    });
  });

  group('sign in', () {
    testWidgets('a doctor gets the doctor panel and can switch pages',
        (tester) async {
      desktopWindow(tester);
      await tester.pumpWidget(DiaMatePanelApp(auth: auth));

      await signIn(tester, 'doctor@example.com');

      expect(find.text('Doctor panel'), findsOneWidget);
      expect(find.text('Dr. Elif Demir'), findsOneWidget);
      expect(find.text('The patients who share their data with you.'),
          findsOneWidget);
      expect(find.text('Doctors'), findsNothing);

      await tester.tap(find.text('Alerts'));
      await tester.pumpAndSettle();

      expect(find.text('Glucose alerts of your patients.'), findsOneWidget);
    });

    testWidgets('an admin gets the admin panel and can sign out',
        (tester) async {
      desktopWindow(tester);
      await tester.pumpWidget(DiaMatePanelApp(auth: auth));

      await signIn(tester, 'admin@example.com');

      expect(find.text('Admin panel'), findsOneWidget);
      expect(find.text('Food catalog'), findsOneWidget);
      expect(find.text('Patients'), findsNothing);

      await tester.tap(find.byTooltip('Sign out'));
      await tester.pumpAndSettle();

      expect(find.text('Sign in'), findsOneWidget);
      expect(backend.paths, contains('/api/v1/auth/logout'));
      expect(await TokenStorage.readValidToken(), isNull);
    });

    for (final email in ['patient@example.com', 'caregiver@example.com']) {
      testWidgets('$email is sent to the mobile app and signed out',
          (tester) async {
        desktopWindow(tester);
        await tester.pumpWidget(DiaMatePanelApp(auth: auth));

        await signIn(tester, email);

        expect(find.textContaining('This panel is for doctors and admins'),
            findsOneWidget);
        expect(find.text('Sign in'), findsOneWidget);
        expect(await TokenStorage.readValidToken(), isNull);
      });
    }

    testWidgets('a wrong password shows one message', (tester) async {
      desktopWindow(tester);
      await tester.pumpWidget(DiaMatePanelApp(auth: auth));

      await signIn(tester, 'doctor@example.com', password: 'wrong-pass');

      expect(find.text('Incorrect email or password.'), findsOneWidget);
    });

    testWidgets('empty fields are not sent', (tester) async {
      desktopWindow(tester);
      await tester.pumpWidget(DiaMatePanelApp(auth: auth));

      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();

      expect(find.text('Please enter your email and password.'),
          findsOneWidget);
      expect(backend.paths, isEmpty);
    });
  });

  testWidgets('on a narrow window the menu is in a drawer', (tester) async {
    desktopWindow(tester, width: 700);
    await tester.pumpWidget(DiaMatePanelApp(auth: auth));
    await signIn(tester, 'doctor@example.com');

    expect(find.text('Doctor panel'), findsNothing); // menu closed

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reports'));
    await tester.pumpAndSettle();

    expect(find.text('Health reports of your patients.'), findsOneWidget);
    expect(find.text('Doctor panel'), findsNothing); // drawer closed again
  });
  testWidgets('a page keeps its state when the window crosses the breakpoint',
      (tester) async {
    desktopWindow(tester, width: 1400);
    await tester.pumpWidget(MaterialApp(
      home: PanelShell(
        user: const AppUser(
          id: 2, firstName: 'Elif', lastName: 'Kaya',
          email: 'doctor@example.com', role: UserRole.doctor,
        ),
        onSignOut: () async {},
        sections: [
          PanelSection(
            title: 'Notes',
            icon: Icons.note,
            description: 'A page with state.',
            builder: (_) => const TextField(),
          ),
        ],
      ),
    ));
    await tester.enterText(find.byType(TextField), 'half-written note');

    // Narrow: the menu moves into a drawer; then wide again.
    desktopWindow(tester, width: 700);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Open navigation menu'), findsOneWidget);
    expect(find.text('half-written note'), findsOneWidget);

    desktopWindow(tester, width: 1400);
    await tester.pumpAndSettle();
    expect(find.text('half-written note'), findsOneWidget);
  });
}
