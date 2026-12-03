import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/models/user_role.dart';
import 'package:gradia/navigation/session_navigation.dart';
import 'package:gradia/screens/doctor_web_only_screen.dart';
import 'package:gradia/screens/role_selection_screen.dart';

// Doctors use the web panel: the app offers no "Doctor" sign-in and only tells
// a doctor account where to go.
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

  test('a doctor account gets the web panel notice as its home', () {
    expect(homeScreenFor(UserRole.doctor), isA<DoctorWebOnlyScreen>());
  });

  testWidgets('the notice points to the web panel and offers sign out',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: DoctorWebOnlyScreen()));

    expect(find.text('Doctors use the web panel'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
  });
}
