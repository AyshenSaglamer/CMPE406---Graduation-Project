import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/models/app_user.dart';
import 'package:gradia/models/user_role.dart';
import 'package:gradia/navigation/session_navigation.dart';
import 'package:gradia/screens/role_selection_screen.dart';
import 'package:gradia/screens/web_panel_only_screen.dart';

// Doctors and admins use the web panel: the app offers no "Doctor" sign-in and
// only tells such an account where to go.
void main() {
  testWidgets('the first screen has no Doctor option', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: RoleSelectionScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Continue as Patient'), findsOneWidget);
    expect(find.text('Continue as Caregiver'), findsOneWidget);
    expect(find.text('Continue as Doctor'), findsNothing);
  });

  test('doctor and admin accounts get the web panel notice as their home', () {
    expect(homeScreenFor(UserRole.doctor), isA<WebPanelOnlyScreen>());
    expect(homeScreenFor(UserRole.admin), isA<WebPanelOnlyScreen>());
  });

  test('ADMIN is a known role (it used to fail to parse)', () {
    final user = AppUser.fromJson({
      'id': 1,
      'firstName': 'Ada',
      'lastName': 'Admin',
      'email': 'admin@example.com',
      'role': 'ADMIN',
    });

    expect(user.role, UserRole.admin);
    expect(user.toJson()['role'], 'ADMIN');
    expect(UserRole.admin.usesWebPanel, isTrue);
    expect(UserRole.doctor.usesWebPanel, isTrue);
    expect(UserRole.patient.usesWebPanel, isFalse);
    expect(UserRole.caregiver.usesWebPanel, isFalse);
  });

  testWidgets('the notice points to the web panel and offers sign out',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: WebPanelOnlyScreen()));

    expect(find.text('Please use the web panel'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
  });
}
