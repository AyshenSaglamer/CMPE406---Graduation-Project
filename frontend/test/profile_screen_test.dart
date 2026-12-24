import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/models/user_role.dart';
import 'package:gradia/screens/caregiver_dashboard_screen.dart';
import 'package:gradia/screens/login_screen.dart';
import 'package:gradia/screens/profile_screen.dart';
import 'package:gradia/services/api_client.dart';
import 'package:gradia/services/auth_service.dart';
import 'package:gradia/services/token_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late AuthService auth;
  late List<http.Request> passwordRequests;
  late http.Response passwordAnswer;

  http.Response json(int status, Object body) => http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json'},
      );

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await TokenStorage.save(
      token: 'token-7',
      expiresInSeconds: 3600,
      userJson: jsonEncode({
        'id': 7,
        'firstName': 'Test',
        'lastName': 'Hasta',
        'email': 't@example.com',
        'role': 'CAREGIVER',
      }),
    );
    passwordRequests = [];
    passwordAnswer = http.Response('', 204);
    auth = AuthService(ApiClient(httpClient: MockClient((request) async {
      if (request.url.path == '/api/v1/users/me') {
        return json(200, {
          'id': 7,
          'dateOfBirth': '1990-05-14',
          'gender': 'FEMALE',
        });
      }
      expect(request.url.path, '/api/v1/auth/password');
      passwordRequests.add(request);
      return passwordAnswer;
    })));
    await auth.restoreSession();
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: ProfileScreen(auth: auth)));
    await tester.pumpAndSettle();
  }

  Future<void> submit(
    WidgetTester tester,
    String current,
    String next,
    String confirm,
  ) async {
    await tester.enterText(find.byType(TextField).at(0), current);
    await tester.enterText(find.byType(TextField).at(1), next);
    await tester.enterText(find.byType(TextField).at(2), confirm);
    await tester.tap(find.text('Save new password'));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the account details', (tester) async {
    await open(tester);

    expect(find.text('Test Hasta'), findsOneWidget);
    expect(find.text('t@example.com'), findsOneWidget);
    expect(find.text('Caregiver'), findsOneWidget);
    expect(find.text('14/05/1990'), findsOneWidget);
    expect(find.text('Female'), findsOneWidget);
  });

  testWidgets('changes the password and empties the form', (tester) async {
    await open(tester);
    await submit(tester, 'OldPass123', 'NewPass456', 'NewPass456');

    expect(jsonDecode(passwordRequests.single.body), {
      'currentPassword': 'OldPass123',
      'newPassword': 'NewPass456',
    });
    expect(find.text('Password changed. Other devices were signed out.'),
        findsOneWidget);
    for (var i = 0; i < 3; i++) {
      final field = tester.widget<TextField>(find.byType(TextField).at(i));
      expect(field.controller!.text, isEmpty);
    }
    // Still logged in on this device.
    expect(await TokenStorage.readValidToken(), 'token-7');
  });

  testWidgets('a wrong current password is shown under its field',
      (tester) async {
    passwordAnswer = json(400, {
      'detail': 'Validation failed',
      'errors': {'currentPassword': 'The current password is wrong'},
    });
    await open(tester);
    await submit(tester, 'Wrong12345', 'NewPass456', 'NewPass456');

    expect(find.text('The current password is wrong'), findsOneWidget);
    expect(await TokenStorage.readValidToken(), 'token-7');
  });

  testWidgets('mistakes in the form are not sent', (tester) async {
    await open(tester);

    await submit(tester, '', 'short', 'other');
    expect(find.text('Enter your current password.'), findsOneWidget);
    expect(find.text('Password must be at least 8 characters.'),
        findsOneWidget);
    expect(find.text('Passwords do not match.'), findsOneWidget);

    await submit(tester, 'OldPass123', 'OldPass123', 'OldPass123');
    expect(find.text('Choose a password different from the current one.'),
        findsOneWidget);

    expect(passwordRequests, isEmpty);
  });

  testWidgets('the caregiver More tab opens it, without empty options',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: CaregiverDashboardScreen()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();

    expect(find.text('Privacy & Security'), findsNothing);
    await tester.tap(find.text('Profile & Settings'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileScreen), findsOneWidget);
  });

  testWidgets('the login screen has no dead "Forgot password?" button',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: LoginScreen(role: UserRole.patient)),
    );
    expect(find.text('Forgot password?'), findsNothing);
    expect(find.text('Log In'), findsOneWidget);
  });
}
