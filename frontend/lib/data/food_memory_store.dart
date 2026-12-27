import '../services/api_client.dart';
import '../services/auth_service.dart';

/// Smart Food Memory: Ayşen's descriptive nutrition analyses of the meal
/// logs (ai-service, passed through unchanged by Spring):
///   GET /api/v1/ai/patients/{id}/nutrition?periodDays=3|7
///   GET /api/v1/ai/patients/{id}/nutrition/comparison?periodDays=3|7
///   GET /api/v1/ai/patients/{id}/nutrition/weekly
///   GET /api/v1/ai/patients/{id}/nutrition/patterns?periodDays=3|7
///   GET /api/v1/ai/patients/{id}/meals/{mealId}/response
/// Every field is read defensively: a missing one is null, zero or empty.
/// They describe logged or estimated amounts; not medical advice.

/// Calories, carbohydrates, protein and fat (a day, a period or an average).
class NutrientAmounts {
  final double caloriesKcal;
  final double carbsG;
  final double proteinG;
  final double fatG;

  const NutrientAmounts({
    this.caloriesKcal = 0,
    this.carbsG = 0,
    this.proteinG = 0,
    this.fatG = 0,
  });

  factory NutrientAmounts.fromJson(Object? value) {
    final json = _map(value);
    return NutrientAmounts(
      caloriesKcal: _number(json['caloriesKcal']) ?? 0,
      carbsG: _number(json['carbsG']) ?? 0,
      proteinG: _number(json['proteinG']) ?? 0,
      fatG: _number(json['fatG']) ?? 0,
    );
  }
}

/// The four nutrients in the order they are shown, with their keys in the
/// ai-service answers.
class Nutrient {
  final String key;
  final String label;
  final String unit;

  const Nutrient(this.key, this.label, this.unit);

  static const calories = Nutrient('caloriesKcal', 'Energy', 'kcal');
  static const carbs = Nutrient('carbsG', 'Carbs', 'g');
  static const protein = Nutrient('proteinG', 'Protein', 'g');
  static const fat = Nutrient('fatG', 'Fat', 'g');

  static const all = [calories, carbs, protein, fat];

  double of(NutrientAmounts amounts) => switch (key) {
        'caloriesKcal' => amounts.caloriesKcal,
        'carbsG' => amounts.carbsG,
        'proteinG' => amounts.proteinG,
        _ => amounts.fatG,
      };
}

class NutritionDay {
  /// "2026-12-14" (the day of the meals in Turkey time).
  final String date;
  final int mealCount;
  final NutrientAmounts amounts;

  const NutritionDay({
    required this.date,
    required this.mealCount,
    required this.amounts,
  });
}

/// Answer of /nutrition.
class NutritionAnalysis {
  final int periodDays;
  final String? startDate;
  final String? endDate;
  final int mealCount;

  /// Days with a logged meal: [dailyAverages] is per such day.
  final int? daysWithMeals;
  final List<NutritionDay> days;
  final NutrientAmounts totals;
  final NutrientAmounts dailyAverages;

  /// Some meals were saved without calories, protein, fat or carbs.
  final bool incomplete;
  final String? disclaimer;

  const NutritionAnalysis({
    required this.periodDays,
    this.startDate,
    this.endDate,
    this.mealCount = 0,
    this.daysWithMeals,
    this.days = const [],
    this.totals = const NutrientAmounts(),
    this.dailyAverages = const NutrientAmounts(),
    this.incomplete = false,
    this.disclaimer,
  });

  factory NutritionAnalysis.fromJson(Map<String, dynamic> json) {
    return NutritionAnalysis(
      periodDays: _number(json['periodDays'])?.toInt() ?? 0,
      startDate: json['startDate'] as String?,
      endDate: json['endDate'] as String?,
      mealCount: _number(json['mealCount'])?.toInt() ?? 0,
      daysWithMeals: _number(json['daysWithMeals'])?.toInt(),
      days: [
        for (final day in _list(json['dailyNutrition']))
          if (day is Map<String, dynamic> && day['date'] is String)
            NutritionDay(
              date: day['date'] as String,
              mealCount: _number(day['mealCount'])?.toInt() ?? 0,
              amounts: NutrientAmounts.fromJson(day),
            ),
      ],
      totals: NutrientAmounts.fromJson(json['periodTotals']),
      dailyAverages: NutrientAmounts.fromJson(json['dailyAverages']),
      incomplete: _incomplete(json),
      disclaimer: json['disclaimer'] as String?,
    );
  }
}

/// One nutrient in "What changed?".
class NutrientChange {
  final double previous;
  final double current;
  final double absoluteChange;

  /// Null when the previous value was 0.
  final double? percentageChange;

  /// INCREASED, DECREASED or UNCHANGED.
  final String direction;

  const NutrientChange({
    required this.previous,
    required this.current,
    required this.absoluteChange,
    this.percentageChange,
    required this.direction,
  });

  bool get increased => direction == 'INCREASED';
  bool get decreased => direction == 'DECREASED';
}

/// Answer of /nutrition/comparison.
class NutritionComparison {
  final int periodDays;
  final String? previousStart;
  final String? previousEnd;
  final String? currentStart;
  final String? currentEnd;

  /// Days with a logged meal in each period.
  final int? previousDays;
  final int? currentDays;

  /// [changes] are averages per day with logged meals; false (an older AI
  /// service): period totals, which also fall when fewer days were logged.
  final bool perLoggedDay;

  /// By nutrient key (caloriesKcal, carbsG, proteinG, fatG).
  final Map<String, NutrientChange> changes;
  final bool incomplete;
  final String? disclaimer;

  const NutritionComparison({
    required this.periodDays,
    this.previousStart,
    this.previousEnd,
    this.currentStart,
    this.currentEnd,
    this.previousDays,
    this.currentDays,
    this.perLoggedDay = false,
    this.changes = const {},
    this.incomplete = false,
    this.disclaimer,
  });

  factory NutritionComparison.fromJson(Map<String, dynamic> json) {
    final previous = _map(json['previousPeriod']);
    final current = _map(json['currentPeriod']);
    final changes = <String, NutrientChange>{};
    final averages = _map(json['dailyAverageChanges']);
    final perLoggedDay = averages.isNotEmpty;
    (perLoggedDay ? averages : _map(json['changes'])).forEach((key, value) {
      final change = _map(value);
      if (change.isEmpty) {
        return;
      }
      changes[key] = NutrientChange(
        previous: _number(change['previous']) ?? 0,
        current: _number(change['current']) ?? 0,
        absoluteChange: _number(change['absoluteChange']) ?? 0,
        percentageChange: _number(change['percentageChange']),
        direction: change['direction'] as String? ?? 'UNCHANGED',
      );
    });
    return NutritionComparison(
      periodDays: _number(json['periodDays'])?.toInt() ?? 0,
      previousStart: previous['startDate'] as String?,
      previousEnd: previous['endDate'] as String?,
      currentStart: current['startDate'] as String?,
      currentEnd: current['endDate'] as String?,
      previousDays: _number(previous['daysWithMeals'])?.toInt(),
      currentDays: _number(current['daysWithMeals'])?.toInt(),
      perLoggedDay: perLoggedDay,
      changes: changes,
      incomplete: _incomplete(json),
      disclaimer: json['disclaimer'] as String?,
    );
  }
}

/// Answer of /nutrition/weekly.
class WeeklyNutritionSummary {
  final int mealCount;
  final NutrientAmounts dailyAverages;
  final List<String> messages;
  final String? disclaimer;

  const WeeklyNutritionSummary({
    this.mealCount = 0,
    this.dailyAverages = const NutrientAmounts(),
    this.messages = const [],
    this.disclaimer,
  });

  factory WeeklyNutritionSummary.fromJson(Map<String, dynamic> json) {
    return WeeklyNutritionSummary(
      mealCount: _number(json['mealCount'])?.toInt() ?? 0,
      dailyAverages: NutrientAmounts.fromJson(json['dailyAverages']),
      messages: _texts(json['summaryMessages']),
      disclaimer: json['disclaimer'] as String?,
    );
  }
}

/// Answer of /nutrition/patterns.
class NutritionPatterns {
  final int daysWithLoggedMeals;
  final List<String> daysWithoutLoggedMeals;
  final bool similarCarbDays;
  final List<String> observations;
  final String? disclaimer;

  const NutritionPatterns({
    this.daysWithLoggedMeals = 0,
    this.daysWithoutLoggedMeals = const [],
    this.similarCarbDays = false,
    this.observations = const [],
    this.disclaimer,
  });

  factory NutritionPatterns.fromJson(Map<String, dynamic> json) {
    return NutritionPatterns(
      daysWithLoggedMeals: _number(json['daysWithLoggedMeals'])?.toInt() ?? 0,
      daysWithoutLoggedMeals: _texts(json['daysWithoutLoggedMeals']),
      similarCarbDays:
          _map(json['repeatedCarbohydratePattern'])['detected'] == true,
      observations: _texts(json['observations']),
      disclaimer: json['disclaimer'] as String?,
    );
  }
}

/// A glucose reading the meal response used.
class ResponseReading {
  final double valueMgDl;
  final DateTime? time;

  /// Only for the reading after the meal.
  final double? minutesAfterMeal;

  const ResponseReading({
    required this.valueMgDl,
    this.time,
    this.minutesAfterMeal,
  });

  static ResponseReading? fromJson(Object? value) {
    final json = _map(value);
    final mgDl = _number(json['valueMgDl']);
    if (mgDl == null) {
      return null;
    }
    final time = json['measurementTime'];
    return ResponseReading(
      valueMgDl: mgDl,
      time: time is String ? DateTime.tryParse(time)?.toLocal() : null,
      minutesAfterMeal: _number(json['minutesAfterMeal']),
    );
  }
}

/// Answer of /meals/{mealId}/response.
class MealResponse {
  /// SUCCESS or NOT_ENOUGH_DATA.
  final String status;
  final ResponseReading? before;
  final ResponseReading? after;
  final double? changeMgDl;
  final bool beforeFound;
  final bool afterFound;
  final String? message;
  final String? disclaimer;

  const MealResponse({
    required this.status,
    this.before,
    this.after,
    this.changeMgDl,
    this.beforeFound = false,
    this.afterFound = false,
    this.message,
    this.disclaimer,
  });

  bool get hasResult =>
      status == 'SUCCESS' && before != null && after != null;

  factory MealResponse.fromJson(Map<String, dynamic> json) {
    final before = ResponseReading.fromJson(json['preMealGlucose']);
    final after = ResponseReading.fromJson(json['postMealGlucose']);
    return MealResponse(
      status: json['status'] as String? ?? 'NOT_ENOUGH_DATA',
      before: before,
      after: after,
      changeMgDl: _number(json['observedChangeMgDl']),
      beforeFound: json['preMealMeasurementFound'] == true || before != null,
      afterFound: json['postMealMeasurementFound'] == true || after != null,
      message: json['message'] as String?,
      disclaimer: json['disclaimer'] as String?,
    );
  }
}

class FoodMemoryStore {
  FoodMemoryStore({ApiClient? api}) : _api = api ?? apiClient;

  final ApiClient _api;

  /// The periods the AI service supports.
  static const List<int> periods = [3, 7];

  Future<NutritionAnalysis> analysis({
    required int periodDays,
    int? patientId,
  }) async {
    return NutritionAnalysis.fromJson(
      await _get(patientId, 'nutrition?periodDays=$periodDays'),
    );
  }

  Future<NutritionComparison> comparison({
    required int periodDays,
    int? patientId,
  }) async {
    return NutritionComparison.fromJson(
      await _get(patientId, 'nutrition/comparison?periodDays=$periodDays'),
    );
  }

  Future<WeeklyNutritionSummary> weekly({int? patientId}) async {
    return WeeklyNutritionSummary.fromJson(
      await _get(patientId, 'nutrition/weekly'),
    );
  }

  Future<NutritionPatterns> patterns({
    required int periodDays,
    int? patientId,
  }) async {
    return NutritionPatterns.fromJson(
      await _get(patientId, 'nutrition/patterns?periodDays=$periodDays'),
    );
  }

  Future<MealResponse> mealResponse({
    required int mealId,
    int? patientId,
  }) async {
    return MealResponse.fromJson(
      await _get(patientId, 'meals/$mealId/response'),
    );
  }

  /// [patientId] null = the logged-in patient.
  Future<Map<String, dynamic>> _get(int? patientId, String path) async {
    final id = patientId ?? authService.currentUser?.id;
    if (id == null) {
      throw StateError('No logged-in user.');
    }
    final json = await _api.get('/ai/patients/$id/$path');
    return json is Map<String, dynamic> ? json : const {};
  }
}

final foodMemoryStore = FoodMemoryStore();

bool _incomplete(Map<String, dynamic> json) =>
    _map(json['dataQuality'])['hasIncompleteNutrition'] == true;

Map<String, dynamic> _map(Object? value) =>
    value is Map<String, dynamic> ? value : const {};

List<dynamic> _list(Object? value) => value is List ? value : const [];

List<String> _texts(Object? value) => [
      for (final item in _list(value))
        if (item is String && item.trim().isNotEmpty) item.trim(),
    ];

double? _number(Object? value) => value is num ? value.toDouble() : null;
