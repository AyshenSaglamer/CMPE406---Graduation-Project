// End-to-end test of Smart Food Memory against a running DiaMate stack
// (backend + ai-service + food-vision + database). It does NOT run in CI
// (`flutter test` only runs test/): it needs the services and a device.
//
// 1. Start the stack, with the backend reachable from the emulator at
//    http://10.0.2.2:8080 (docker-compose.override.yml with
//    "127.0.0.1:8080:8080" for the backend, see the README):
//      docker compose up -d --build database migrate backend ai-service food-vision
// 2. Serve a meal photo the food model knows (e.g. lahmacun) as e2e_meal.jpg
//    from this PC (photos are not kept in Git; the emulator reaches the PC at
//    10.0.2.2, and installing the test app wipes the app's own folder):
//      python -m http.server 8099 --bind 127.0.0.1 --directory <folder with e2e_meal.jpg>
//    or pass --dart-define=E2E_MEAL_PHOTO=<http URL or a path on the device>.
// 3. Run:
//      flutter test integration_test/food_memory_e2e_test.dart -d emulator-5554
//
// What it does: registers a new patient (so the 5-photos-a-day limit and
// old data never get in the way), saves through the API meals in the last
// 7 days and the 7 days before plus glucose around one meal, then in the app:
// logs in, adds a meal from the photo (real food recognition, confirm, save),
// opens Food Memory and checks the analyses, "What changed?", the weekly
// summary, the patterns and the glucose change around the meal.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/config/api_config.dart';
import 'package:gradia/main.dart' as app;
import 'package:gradia/screens/food_camera_screen.dart';
import 'package:gradia/screens/food_memory_screen.dart';
import 'package:gradia/utils/client_uuid.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';

const String _photo = String.fromEnvironment(
  'E2E_MEAL_PHOTO',
  defaultValue: 'http://10.0.2.2:8099/e2e_meal.jpg',
);

const String _password = 'Food-Memory-E2E-2026';

Future<List<int>> _photoBytes() async {
  if (_photo.startsWith('http')) {
    final response = await http.get(Uri.parse(_photo));
    if (response.statusCode != 200) {
      throw StateError('Meal photo $_photo: HTTP ${response.statusCode}');
    }
    return response.bodyBytes;
  }
  final file = File(_photo);
  if (!file.existsSync()) {
    throw StateError('Meal photo not found on the device: $_photo '
        '(see the comment at the top of this file).');
  }
  return file.readAsBytes();
}

/// Talks to the backend directly to prepare the patient's history.
class _Api {
  _Api(this.email);

  final String email;
  final String _base = '${ApiConfig.baseUrl}${ApiConfig.apiPrefix}';
  late String _token;
  late int patientId;

  Future<Map<String, dynamic>> _send(String path, Object body,
      {bool auth = true}) async {
    final response = await http.post(
      Uri.parse('$_base$path'),
      headers: {
        'Content-Type': 'application/json',
        if (auth) 'Authorization': 'Bearer $_token',
      },
      body: jsonEncode(body),
    );
    if (response.statusCode >= 300) {
      throw StateError('POST $path: ${response.statusCode} ${response.body}');
    }
    return response.body.isEmpty
        ? const {}
        : jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<void> registerPatient() async {
    await _send(
      '/auth/register',
      {
        'firstName': 'Food',
        'lastName': 'Memory',
        'email': email,
        'password': _password,
        'role': 'PATIENT',
        'dateOfBirth': '1995-05-05',
        'gender': 'FEMALE',
      },
      auth: false,
    );
    final login = await _send(
      '/auth/login',
      {'email': email, 'password': _password},
      auth: false,
    );
    _token = login['accessToken'] as String;
    patientId = ((login['user'] as Map)['id'] as num).toInt();
  }

  Future<void> meal(
    DateTime eatenAt,
    String description, {
    required num carbs,
    required num kcal,
    required num protein,
    required num fat,
  }) =>
      _send('/patients/$patientId/meal-logs', {
        'mealType': 'LUNCH',
        'eatenAt': eatenAt.toUtc().toIso8601String(),
        'description': description,
        'carbsG': carbs,
        'caloriesKcal': kcal,
        'proteinG': protein,
        'fatG': fat,
        'clientUuid': newClientUuid(),
      });

  Future<void> glucose(DateTime at, int value) =>
      _send('/patients/$patientId/glucose-logs', {
        'glucoseValue': value,
        'measurementTime': at.toUtc().toIso8601String(),
        'clientUuid': newClientUuid(),
      });
}

/// Pumps until [finder] finds something (network calls take real time).
Future<void> _waitFor(WidgetTester tester, Finder finder,
    {Duration timeout = const Duration(seconds: 90)}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 200));
    if (finder.evaluate().isNotEmpty) {
      return;
    }
  }
  throw TestFailure('Timed out after $timeout waiting for $finder');
}

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    300,
    scrollable: find
        .descendant(
          of: find.byKey(const Key('food-memory-list')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Smart Food Memory: photo meal to analyses and meal response',
      (tester) async {
    final photo = await _photoBytes();
    defaultMealPhotoPicker = (_) async => PickedPhoto(
          bytes: Uint8List.fromList(photo),
          filename: 'meal.jpg',
        );

    // ---------- History, saved through the API ----------
    final api = _Api(
        'food.memory.e2e.${DateTime.now().millisecondsSinceEpoch}@diamate.test');
    await api.registerPatient();

    final now = DateTime.now();
    // The 7 days before (for "What changed?").
    await api.meal(now.subtract(const Duration(days: 10)), 'Pasta',
        carbs: 80, kcal: 650, protein: 22, fat: 18);
    await api.meal(now.subtract(const Duration(days: 9)), 'Rice and beans',
        carbs: 70, kcal: 560, protein: 18, fat: 12);
    // The last 7 days.
    await api.meal(now.subtract(const Duration(days: 2)), 'Chicken salad',
        carbs: 25, kcal: 420, protein: 35, fat: 20);
    final menemenAt = now.subtract(const Duration(hours: 3));
    await api.meal(menemenAt, 'Menemen',
        carbs: 20, kcal: 300, protein: 18, fat: 20);
    // Glucose 15 minutes before and 2 hours after the menemen: +55 mg/dL.
    await api.glucose(menemenAt.subtract(const Duration(minutes: 15)), 110);
    await api.glucose(menemenAt.add(const Duration(minutes: 120)), 165);

    // ---------- The app ----------
    // Start signed out: an earlier run may have left its session (tokens,
    // offline queue) on the device.
    await const FlutterSecureStorage().deleteAll();
    await app.main();
    await _waitFor(tester, find.text('Continue as Patient'));
    await tester.tap(find.text('Continue as Patient'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), api.email);
    await tester.enterText(fields.at(1), _password);
    await tester.tap(find.text('Log In'));
    await _waitFor(tester, find.byKey(const Key('home-food-memory')));

    // A meal from the photo: real recognition, confirm, save.
    await tester.tap(find.text('Add').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add a meal record'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take a photo of your meal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose from gallery'));

    final useFoods = find.textContaining(RegExp(r'^Use \d+ foods?$'));
    await _waitFor(tester, useFoods);
    await tester.tap(useFoods);
    await tester.pumpAndSettle();

    final description = tester
        .widgetList<TextField>(find.byType(TextField))
        .map((f) => f.controller?.text ?? '')
        .firstWhere((text) => text.isNotEmpty, orElse: () => '');
    expect(description, isNotEmpty,
        reason: 'the recognised food fills the meal description');

    // Close the keyboard and the message about the photo: the message sits
    // over the save button at the bottom of the screen.
    FocusManager.instance.primaryFocus?.unfocus();
    for (final messenger in tester.stateList<ScaffoldMessengerState>(
        find.byType(ScaffoldMessenger))) {
      messenger.clearSnackBars();
    }
    await tester.pumpAndSettle();
    final save = find.text('Save Meal Record');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await _waitFor(tester, find.byKey(const Key('home-food-memory')));
    await tester.pumpAndSettle();

    // ---------- Food Memory ----------
    await tester.tap(find.byKey(const Key('home-food-memory')));
    await tester.pumpAndSettle();

    // Last 7 days: chicken salad, menemen and the photo meal.
    final mealCount = find.byKey(const Key('food-memory-meal-count'));
    await _waitFor(tester, mealCount);
    expect(
      tester.widget<Text>(mealCount).data,
      startsWith('3 meals'),
    );

    // "What changed?" compares the average per logged day with the 7 days
    // before (pasta 650 kcal, rice 560 kcal).
    await _waitFor(tester, find.textContaining('605 kcal →'));

    await _scrollTo(tester, find.text('Weekly summary'));
    await _waitFor(
        tester, find.text('3 meals were included in the 7-day analysis.'));

    await _scrollTo(tester, find.text('Patterns'));
    await _waitFor(tester,
        find.textContaining('day(s) in the analysis period contain no logged meals'));

    // The meal saved from the photo is in the list, with its description.
    await _scrollTo(tester, find.text(description));
    expect(find.text(description), findsOneWidget);

    // Glucose around the menemen.
    await _scrollTo(tester, find.text('Menemen'));
    await tester.tap(find.text('Menemen'));
    await _waitFor(tester, find.byKey(const Key('meal-response-change')));
    expect(find.text('Observed change: +55 mg/dL'), findsOneWidget);
    expect(find.text('110 mg/dL'), findsOneWidget);
    expect(find.text('165 mg/dL'), findsOneWidget);

    // Close the sheet; with 3 days there is no meal in the 3 days before, so
    // "What changed?" says so while the other parts still show.
    Navigator.of(tester.element(find.byType(MealResponseSheet))).pop();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Last 3 days'),
      -300,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('food-memory-list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('Last 3 days'));
    await _waitFor(
        tester,
        find.text(
            'At least one meal is needed in the 3 days before, to compare with'));
    expect(find.text('Last 3 days vs the 3 days before'), findsOneWidget);
  });
}
