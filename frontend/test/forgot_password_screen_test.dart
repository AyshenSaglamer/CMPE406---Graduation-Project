import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/models/user_role.dart';
import 'package:gradia/screens/forgot_password_screen.dart';
import 'package:gradia/screens/login_screen.dart';
import 'package:gradia/services/api_client.dart';
import 'package:gradia/services/auth_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late List<http.Request> requests;
  late http.Response answer;
  String? result;

  Finder field(String name) => find.byKey(ValueKey('reset_$name'));

  http.Response problem(int status, Map<String, Object> body) => http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/problem+json'},
      );

  setUp(() {
    requests = [];
    answer = http.Response('', 204);
    result = null;
  });

  Future<void> open(WidgetTester tester, {String email = ''}) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final auth = AuthService(ApiClient(httpClient: MockClient((request) async {
      requests.add(request);
      return answer;
    })));
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await Navigator.push<String>(
              context,
              MaterialPageRoute(
                builder: (_) => ForgotPasswordScreen(email: email, auth: auth),
              ),
            );
          },
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  Future<void> fill(
      WidgetTester tester, String code, String next, String confirm) async {
    await tester.enterText(field('code'), code);
    await tester.enterText(field('newPassword'), next);
    await tester.enterText(field('confirm'), confirm);
    await tap(tester, 'Save new password');
  }

  testWidgets('email, then code and new password', (tester) async {
    await open(tester, email: 'a@example.com');
    await tap(tester, 'Send code');

    expect(requests.single.url.path, '/api/v1/auth/password/forgot');
    expect(jsonDecode(requests.single.body), {'email': 'a@example.com'});
    expect(requests.single.headers.containsKey('Authorization'), isFalse);
    // Does not claim that the account exists.
    expect(find.textContaining('If this email has a DiaMate account'),
        findsOneWidget);

    await fill(tester, '012345', 'NewPass456', 'NewPass456');

    expect(requests.last.url.path, '/api/v1/auth/password/reset');
    expect(jsonDecode(requests.last.body), {
      'email': 'a@example.com',
      'code': '012345',
      'newPassword': 'NewPass456',
    });
    expect(result, 'a@example.com');
    expect(find.byType(ForgotPasswordScreen), findsNothing);
  });

  testWidgets('a wrong code is shown under its field', (tester) async {
    await open(tester, email: 'a@example.com');
    await tap(tester, 'I already have a code');
    expect(requests, isEmpty);

    answer = problem(400, {
      'detail': 'Validation failed',
      'errors': {'code': 'The code is wrong or has expired'},
    });
    await fill(tester, '111111', 'NewPass456', 'NewPass456');

    expect(find.text('The code is wrong or has expired'), findsOneWidget);
    expect(result, isNull);
    expect(find.byType(ForgotPasswordScreen), findsOneWidget);
  });

  testWidgets('mistakes in the form are not sent', (tester) async {
    await open(tester, email: 'not-an-email');
    await tap(tester, 'Send code');
    expect(find.text('Enter a valid email address.'), findsOneWidget);

    await tester.enterText(field('email'), 'a@example.com');
    await tap(tester, 'I already have a code');
    await fill(tester, '12', 'short', 'other');
    expect(find.text('Enter the 6-digit code from the email.'), findsOneWidget);
    expect(
        find.text('Password must be at least 8 characters.'), findsOneWidget);
    expect(find.text('Passwords do not match.'), findsOneWidget);

    expect(requests, isEmpty);
  });

  testWidgets('without a mail server the reason is shown', (tester) async {
    answer = problem(503, {
      'detail': 'Password reset by email is not available on this server',
    });
    await open(tester, email: 'a@example.com');
    await tap(tester, 'Send code');

    expect(find.byType(SnackBar), findsOneWidget);
    expect(field('email'), findsOneWidget); // still the first step
  });

  testWidgets('the login screen opens it with the typed email',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: LoginScreen(role: UserRole.patient)),
    );
    await tester.enterText(find.byType(TextField).first, 'a@example.com');
    await tap(tester, 'Forgot password?');

    expect(find.byType(ForgotPasswordScreen), findsOneWidget);
    expect(tester.widget<TextField>(field('email')).controller!.text,
        'a@example.com');
  });
}
