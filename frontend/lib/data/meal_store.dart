import '../utils/api_enums.dart';
import 'log_store.dart';

class MealRecord implements LogRecord {
  @override
  final int id;

  /// Display label, e.g. "Breakfast".
  final String mealType;
  final DateTime eatenAt;
  final String? description;
  final double? carbsG;

  /// Saved from a meal photo's estimate; null when unknown.
  final double? caloriesKcal;
  final double? proteinG;
  final double? fatG;

  const MealRecord({
    required this.id,
    required this.mealType,
    required this.eatenAt,
    this.description,
    this.carbsG,
    this.caloriesKcal,
    this.proteinG,
    this.fatG,
  });

  @override
  DateTime get time => eatenAt;

  /// Mirrors the backend MealLogResponse.
  factory MealRecord.fromJson(Map<String, dynamic> json) {
    return MealRecord(
      id: (json['id'] as num).toInt(),
      mealType: labelForApiValue(mealTypeOptions, json['mealType'] as String?),
      eatenAt: parseApiTime(json['eatenAt']),
      description: json['description'] as String?,
      carbsG: parseApiDecimal(json['carbsG']),
      caloriesKcal: parseApiDecimal(json['caloriesKcal']),
      proteinG: parseApiDecimal(json['proteinG']),
      fatG: parseApiDecimal(json['fatG']),
    );
  }
}

final mealStore = LogStore<MealRecord>(
  resource: 'meal-logs',
  fromJson: MealRecord.fromJson,
);
