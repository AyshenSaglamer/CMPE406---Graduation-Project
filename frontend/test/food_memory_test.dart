import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/data/food_memory_store.dart';
import 'package:gradia/data/log_store.dart';
import 'package:gradia/data/meal_store.dart';
import 'package:gradia/screens/food_memory_screen.dart';
import 'package:gradia/services/api_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

// Shaped like Ayşen's ai-service answers (nutrition_*_service.py,
// meal_response_service.py), which Spring passes on unchanged.

Map<String, dynamic> sampleAnalysis({int periodDays = 7}) => {
      'status': 'SUCCESS',
      'periodDays': periodDays,
      'startDate': '2026-12-08',
      'endDate': '2026-12-14',
      'mealCount': 4,
      'dailyNutrition': [
        {
          'date': '2026-12-13',
          'mealCount': 2,
          'caloriesKcal': 900.0,
          'carbsG': 110.0,
          'proteinG': 40.0,
          'fatG': 30.0,
        },
        {
          'date': '2026-12-14',
          'mealCount': 0,
          'caloriesKcal': 0.0,
          'carbsG': 0.0,
          'proteinG': 0.0,
          'fatG': 0.0,
        },
      ],
      'periodTotals': {
        'caloriesKcal': 1820.0,
        'carbsG': 220.5,
        'proteinG': 80.0,
        'fatG': 61.0,
      },
      'dailyAverages': {
        'caloriesKcal': 260.0,
        'carbsG': 31.5,
        'proteinG': 11.43,
        'fatG': 8.71,
      },
      'dataQuality': {
        'hasIncompleteNutrition': true,
        'missingByNutrient': {'caloriesKcal': true},
      },
      'purpose': 'nutrition_history_analysis',
      'disclaimer': 'Nutrition values summarize logged or estimated data.',
    };

Map<String, dynamic> change(num previous, num current, num? percent,
        String direction) =>
    {
      'previous': previous,
      'current': current,
      'absoluteChange': current - previous,
      'percentageChange': percent,
      'direction': direction,
    };

Map<String, dynamic> sampleComparison() => {
      'status': 'SUCCESS',
      'periodDays': 7,
      'previousPeriod': {'startDate': '2026-12-01', 'endDate': '2026-12-07'},
      'currentPeriod': {'startDate': '2026-12-08', 'endDate': '2026-12-14'},
      'changes': {
        'caloriesKcal': change(1400, 1820, 30.0, 'INCREASED'),
        'carbsG': change(250, 220.5, -11.8, 'DECREASED'),
        'proteinG': change(80, 80, 0.0, 'UNCHANGED'),
        'fatG': change(0, 61, null, 'INCREASED'),
      },
      'dataQuality': {'hasIncompleteNutrition': false},
      'disclaimer': 'Not classified as good or bad.',
    };

Map<String, dynamic> sampleWeekly() => {
      'status': 'SUCCESS',
      'periodDays': 7,
      'mealCount': 4,
      'dailyAverages': sampleAnalysis()['dailyAverages'],
      'highlights': {
        'highestCarbohydrateDay': {'date': '2026-12-13', 'carbsG': 110.0},
        'highestEnergyDay': null,
      },
      'summaryMessages': [
        '4 meals were included in the 7-day analysis.',
        ' ',
        'The highest recorded daily carbohydrate total occurred on 2026-12-13 (110.00 g).',
      ],
    };

Map<String, dynamic> samplePatterns() => {
      'status': 'SUCCESS',
      'periodDays': 7,
      'daysWithLoggedMeals': 3,
      'daysWithoutLoggedMeals': ['2026-12-14'],
      'repeatedCarbohydratePattern': {'detected': true, 'matchingDays': []},
      'observations': [
        '4 day(s) in the analysis period contain no logged meals.',
        'Similar recorded daily carbohydrate totals were observed on multiple days.',
      ],
    };

Map<String, dynamic> sampleResponse() => {
      'status': 'SUCCESS',
      'mealTime': '2026-12-14T09:00:00+00:00',
      'preMealGlucose': {
        'valueMgDl': 110.0,
        'measurementTime': '2026-12-14T08:45:00+00:00',
      },
      'postMealGlucose': {
        'valueMgDl': 165.0,
        'measurementTime': '2026-12-14T11:00:00+00:00',
        'minutesAfterMeal': 120.0,
      },
      'observedChangeMgDl': 55.0,
      'purpose': 'historical_meal_response_observation',
      'disclaimer': 'It does not establish that the meal caused the change.',
    };

Map<String, dynamic> mealJson(int id, String description) => {
      'id': id,
      'patientId': 7,
      'mealType': 'LUNCH',
      'eatenAt': DateTime.now()
          .subtract(Duration(hours: id))
          .toUtc()
          .toIso8601String(),
      'description': description,
      'carbsG': 45,
      'caloriesKcal': 345,
      'proteinG': 15,
      'fatG': 11.7,
      'source': 'AI_PHOTO',
    };

class FakeBackend {
  final requests = <http.Request>[];

  /// Status by the last part of the path (nutrition, comparison, weekly,
  /// patterns, response); missing = 200.
  final status = <String, int>{};
  Map<String, dynamic> response = sampleResponse();
  Map<String, dynamic> analysisExtra = {};
  Map<String, dynamic> comparisonExtra = {};

  late final client = MockClient((request) async {
    requests.add(request);
    final path = request.url.path;

    if (request.headers['Authorization'] != 'Bearer test-token') {
      return _json(401, {'detail': 'Authentication required'});
    }

    if (path == '/api/v1/patients/7/meal-logs') {
      return _json(200, {
        'items': [mealJson(1, 'Lahmacun'), mealJson(26, 'Menemen')],
        'totalPages': 1,
      });
    }

    const prefix = '/api/v1/ai/patients/7/';
    if (!path.startsWith(prefix)) {
      return _json(404, {'detail': 'Resource not found'});
    }

    final rest = path.substring(prefix.length);
    final key = rest.split('/').last;
    final code = status[key] ?? 200;
    if (code == 400) {
      return _json(400, {
        'detail': 'One or more fields are invalid',
        'errors': {
          'periodDays':
              'At least one meal is needed in the 7 days before, to compare with',
        },
      });
    }
    if (code != 200) {
      return _json(code, {'detail': 'AI said no ($code)'});
    }

    final days =
        int.tryParse(request.url.queryParameters['periodDays'] ?? '7') ?? 7;
    return switch (rest) {
      'nutrition' => _json(
          200, {...sampleAnalysis(periodDays: days), ...analysisExtra}),
      'nutrition/comparison' =>
        _json(200, {...sampleComparison(), ...comparisonExtra}),
      'nutrition/weekly' => _json(200, sampleWeekly()),
      'nutrition/patterns' => _json(200, samplePatterns()),
      'meals/1/response' => _json(200, response),
      _ => _json(404, {'detail': 'Resource not found'}),
    };
  });

  static http.Response _json(int status, Object body) => http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
}

void main() {
  late FakeBackend backend;
  late FoodMemoryStore store;
  late LogStore<MealRecord> meals;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'test-token',
      'access_token_expires_at':
          DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
    });
    backend = FakeBackend();
    final api = ApiClient(httpClient: backend.client);
    store = FoodMemoryStore(api: api);
    meals = LogStore<MealRecord>(
      resource: 'meal-logs',
      fromJson: MealRecord.fromJson,
      api: api,
    );
  });

  Future<void> pumpScreen(WidgetTester tester,
      {bool showMealResponse = true}) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: FoodMemoryScreen(
        patientId: 7,
        patientName: 'Deniz Su',
        showMealResponse: showMealResponse,
        store: store,
        meals: meals,
      ),
    ));
    await tester.pumpAndSettle();
  }

  group('models', () {
    test('nutrition analysis reads days, totals, averages and quality', () {
      final a = NutritionAnalysis.fromJson(sampleAnalysis());

      expect(a.periodDays, 7);
      expect(a.mealCount, 4);
      expect(a.days, hasLength(2));
      expect(a.days.first.amounts.carbsG, 110);
      expect(a.totals.caloriesKcal, 1820);
      expect(a.dailyAverages.proteinG, 11.43);
      expect(a.incomplete, isTrue);
      expect(Nutrient.fat.of(a.totals), 61);
    });

    test('comparison reads every change, a 0 before has no percentage', () {
      final c = NutritionComparison.fromJson(sampleComparison());

      expect(c.changes.keys,
          containsAll(['caloriesKcal', 'carbsG', 'proteinG', 'fatG']));
      expect(c.changes['caloriesKcal']!.increased, isTrue);
      expect(c.changes['carbsG']!.decreased, isTrue);
      expect(c.changes['fatG']!.percentageChange, isNull);
      expect(c.currentStart, '2026-12-08');
    });

    test('comparison prefers the averages per logged day', () {
      final json = sampleComparison()
        ..['previousPeriod'] = {'daysWithMeals': 7}
        ..['currentPeriod'] = {'daysWithMeals': 3}
        ..['dailyAverageChanges'] = {
          'caloriesKcal': change(1200, 1128, -6.0, 'DECREASED'),
        };
      final c = NutritionComparison.fromJson(json);

      expect(c.perLoggedDay, isTrue);
      expect(c.previousDays, 7);
      expect(c.currentDays, 3);
      expect(c.changes['caloriesKcal']!.current, 1128);
      expect(NutritionComparison.fromJson(sampleComparison()).perLoggedDay,
          isFalse);
    });

    test('weekly summary and patterns drop blank sentences', () {
      expect(WeeklyNutritionSummary.fromJson(sampleWeekly()).messages,
          hasLength(2));
      final p = NutritionPatterns.fromJson(samplePatterns());
      expect(p.daysWithoutLoggedMeals, ['2026-12-14']);
      expect(p.similarCarbDays, isTrue);
      expect(p.observations, hasLength(2));
    });

    test('meal response: a result, or not enough data', () {
      final r = MealResponse.fromJson(sampleResponse());
      expect(r.hasResult, isTrue);
      expect(r.before!.valueMgDl, 110);
      expect(r.after!.minutesAfterMeal, 120);
      expect(r.changeMgDl, 55);

      final none = MealResponse.fromJson({
        'status': 'NOT_ENOUGH_DATA',
        'preMealMeasurementFound': true,
        'postMealMeasurementFound': false,
        'message': 'Suitable glucose measurements were not available.',
      });
      expect(none.hasResult, isFalse);
      expect(none.beforeFound, isTrue);
      expect(none.afterFound, isFalse);
    });

    test('an almost empty answer does not throw', () {
      final a = NutritionAnalysis.fromJson({'status': 'SUCCESS'});
      expect(a.days, isEmpty);
      expect(a.totals.caloriesKcal, 0);
      expect(NutritionComparison.fromJson({}).changes, isEmpty);
      expect(MealResponse.fromJson({}).hasResult, isFalse);
    });
  });

  testWidgets('shows every part for the last 7 days', (tester) async {
    await pumpScreen(tester);

    expect(find.text('Deniz Su'), findsOneWidget);
    expect(find.text('4 meals • 08/12 – 14/12'), findsOneWidget);
    expect(find.text('260 kcal'), findsOneWidget);
    expect(find.text('31.5 g'), findsOneWidget);
    expect(find.textContaining('saved without all amounts'), findsOneWidget);
    // What changed?
    expect(find.text('1400 kcal → 1820 kcal'), findsOneWidget);
    expect(find.text('30%'), findsOneWidget);
    expect(find.text('new'), findsOneWidget);
    // Weekly summary and patterns.
    expect(find.text('4 meals were included in the 7-day analysis.'),
        findsOneWidget);
    expect(find.textContaining('Similar recorded daily carbohydrate'),
        findsOneWidget);
    // Meals.
    expect(find.text('Lahmacun'), findsOneWidget);
    expect(find.text('Menemen'), findsOneWidget);

    final paths = backend.requests.map((r) => r.url.toString()).toList();
    expect(paths.any((p) => p.endsWith('/nutrition?periodDays=7')), isTrue);
    expect(paths.any((p) => p.endsWith('/nutrition/comparison?periodDays=7')),
        isTrue);
    expect(paths.any((p) => p.endsWith('/nutrition/weekly')), isTrue);
    expect(paths.any((p) => p.endsWith('/nutrition/patterns?periodDays=7')),
        isTrue);
  });

  testWidgets('says how many days the averages count', (tester) async {
    backend.analysisExtra = {'daysWithMeals': 3};
    backend.comparisonExtra = {
      'previousPeriod': {'daysWithMeals': 7},
      'currentPeriod': {'daysWithMeals': 3},
      'dailyAverageChanges': {
        'caloriesKcal': change(1200, 1128, -6.0, 'DECREASED'),
      },
    };
    await pumpScreen(tester);

    expect(find.text('Average of the 3 days with logged meals'), findsOneWidget);
    expect(
      find.text('Average per day with logged meals (7 → 3 days logged)'),
      findsOneWidget,
    );
    expect(find.text('1200 kcal → 1128 kcal'), findsOneWidget);
    expect(find.text('6%'), findsOneWidget);
  });

  testWidgets('choosing 3 days asks for 3-day analyses', (tester) async {
    await pumpScreen(tester);
    backend.requests.clear();

    await tester.tap(find.text('Last 3 days'));
    await tester.pumpAndSettle();

    final paths = backend.requests.map((r) => r.url.toString()).toList();
    expect(paths.any((p) => p.endsWith('/nutrition?periodDays=3')), isTrue);
    expect(paths.any((p) => p.endsWith('/nutrition/comparison?periodDays=3')),
        isTrue);
    expect(paths.any((p) => p.endsWith('/nutrition/patterns?periodDays=3')),
        isTrue);
    expect(find.text('Last 3 days vs the 3 days before'), findsOneWidget);
  });

  testWidgets('a part without enough data does not hide the others',
      (tester) async {
    backend.status['comparison'] = 400;
    backend.status['patterns'] = 503;
    await pumpScreen(tester);

    expect(
        find.text(
            'At least one meal is needed in the 7 days before, to compare with'),
        findsOneWidget);
    expect(find.textContaining('not available right now'), findsOneWidget);
    expect(find.text('4 meals • 08/12 – 14/12'), findsOneWidget);
    expect(find.text('Lahmacun'), findsOneWidget);
  });

  testWidgets('tapping a meal shows the glucose change around it',
      (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Lahmacun'));
    await tester.pumpAndSettle();

    expect(find.text('Glucose around this meal'), findsOneWidget);
    expect(find.text('110 mg/dL'), findsOneWidget);
    expect(find.text('165 mg/dL'), findsOneWidget);
    expect(find.text('After 120 min'), findsOneWidget);
    expect(find.text('Observed change: +55 mg/dL'), findsOneWidget);
    expect(find.textContaining('does not establish'), findsOneWidget);
  });

  testWidgets('a meal without readings around it explains what to measure',
      (tester) async {
    backend.response = {
      'status': 'NOT_ENOUGH_DATA',
      'preMealMeasurementFound': false,
      'postMealMeasurementFound': false,
      'message':
          'Suitable glucose measurements were not available before and after this meal.',
    };
    await pumpScreen(tester);

    await tester.tap(find.text('Lahmacun'));
    await tester.pumpAndSettle();

    expect(find.textContaining('were not available before and after'),
        findsOneWidget);
    expect(find.textContaining('about two hours after'), findsOneWidget);
  });

  testWidgets('without the glucose permission meals do not open',
      (tester) async {
    await pumpScreen(tester, showMealResponse: false);

    await tester.tap(find.text('Lahmacun'));
    await tester.pumpAndSettle();

    expect(find.text('Glucose around this meal'), findsNothing);
    expect(
        backend.requests.where((r) => r.url.path.endsWith('/response')),
        isEmpty);
  });
}
