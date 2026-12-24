import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/data/meal_draft.dart';
import 'package:gradia/navigation/meal_photo_recovery.dart';
import 'package:gradia/screens/food_camera_screen.dart';
import 'package:gradia/screens/meal_entry_screen.dart';
import 'package:gradia/services/auth_service.dart';
import 'package:gradia/services/token_storage.dart';

final Uint8List tinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

/// A phone with little memory closes the app while the camera is open. The
/// next start must bring back the meal form and the photo.
void main() {
  final photo = PickedPhoto(bytes: tinyPng, filename: 'meal.jpg');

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
  });

  MealDraft draft({int userId = 7, DateTime? savedAt}) => MealDraft(
        userId: userId,
        savedAt: savedAt ?? DateTime.now(),
        mealType: 'Dinner',
        eatenAt: DateTime(2026, 12, 24, 19, 30),
        description: 'Simit',
        carbs: '55',
        carbsEstimated: true,
        fromPhoto: true,
        aiConfidence: 0.81,
        typedFoods: const ['Tea'],
      );

  Future<void> start(WidgetTester tester, {PickedPhoto? lost}) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: key, home: const Text('Home')),
    );
    await recoverMealPhoto(
      key.currentState!,
      userId: 7,
      lostPhoto: () async => lost,
    );
    // The recognition spinner never settles: a few frames are enough.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('the form is saved while the camera is open, then removed',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    MealDraft? whileOpen;
    await tester.pumpWidget(MaterialApp(
      home: MealEntryScreen(
        patientId: 12,
        patientName: 'Ada',
        photoPicker: (_) async {
          whileOpen = await MealDraftStorage.take();
          await MealDraftStorage.save(whileOpen!);
          return null; // cancelled
        },
      ),
    ));
    await tester.enterText(find.byType(TextField).at(0), 'Soup');
    await tester.enterText(find.byType(TextField).at(1), '20');
    await tester.tap(find.text('Lunch'));
    await tester.tap(find.text('Take a photo of your meal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take a photo'));
    await tester.pumpAndSettle();

    expect(whileOpen!.userId, 7);
    expect(whileOpen!.patientId, 12);
    expect(whileOpen!.patientName, 'Ada');
    expect(whileOpen!.description, 'Soup');
    expect(whileOpen!.carbs, '20');
    expect(whileOpen!.carbsEstimated, isFalse);
    expect(whileOpen!.mealType, 'Lunch');
    // The camera came back normally: nothing to recover later.
    expect(await MealDraftStorage.take(), isNull);
  });

  testWidgets('a lost photo is recognised in the reopened form',
      (tester) async {
    await MealDraftStorage.save(draft());
    await start(tester, lost: photo);

    final camera =
        tester.widget<FoodCameraScreen>(find.byType(FoodCameraScreen));
    expect(camera.initialPhoto, same(photo));
    expect(camera.initialFoods, ['Tea']);
    expect(find.text('Take a photo'), findsNothing); // already analysing
    expect(await MealDraftStorage.take(), isNull);
  });

  testWidgets('without a photo the form comes back as it was', (tester) async {
    await MealDraftStorage.save(draft());
    await start(tester);

    expect(find.byType(FoodCameraScreen), findsNothing);
    TextField field(int i) =>
        tester.widget<TextField>(find.byType(TextField).at(i));
    expect(field(0).controller!.text, 'Simit');
    expect(field(1).controller!.text, '55');
    expect(find.text('Rough estimate from the photo: check it'),
        findsOneWidget);
    expect(find.text('24/12/2026 19:30'), findsOneWidget);
    final dinner =
        tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Dinner'));
    expect(dinner.selected, isTrue);
  });

  testWidgets('nothing opens for no draft, another account or an old draft',
      (tester) async {
    await start(tester, lost: photo);
    expect(find.text('Home'), findsOneWidget);

    await MealDraftStorage.save(draft(userId: 8));
    await start(tester, lost: photo);
    expect(find.text('Home'), findsOneWidget);

    await MealDraftStorage.save(draft(
      savedAt: DateTime.now().subtract(const Duration(hours: 1)),
    ));
    await start(tester, lost: photo);
    expect(find.text('Home'), findsOneWidget);
  });
}
