String formatApiDate(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');

  return '$y-$m-$d';
}

const Map<String, String> genderOptions = {
  'Female': 'FEMALE',
  'Male': 'MALE',
  'Other': 'OTHER',
};

const Map<String, String> glucoseContextOptions = {
  'Fasting': 'FASTING',
  'Before meal': 'BEFORE_MEAL',
  'After meal': 'AFTER_MEAL',
  'Bedtime': 'BEDTIME',
  'Exercise': 'EXERCISE',
  'Other': 'OTHER',
};

const int glucoseMinMgDl = 10;
const int glucoseMaxMgDl = 600;

const Map<String, String> mealTypeOptions = {
  'Breakfast': 'BREAKFAST',
  'Lunch': 'LUNCH',
  'Dinner': 'DINNER',
  'Snack': 'SNACK',
  'Other': 'OTHER',
};

/// The meal type a meal eaten at [time] most likely is, as a key of
/// [mealTypeOptions]: the meal form's starting choice. The same hours as the
/// demo data import (Database/sql/07_app_functions_views.sql).
String mealTypeForTime(DateTime time) {
  final hour = time.hour;
  if (hour >= 5 && hour <= 10) {
    return 'Breakfast';
  }
  if (hour >= 11 && hour <= 14) {
    return 'Lunch';
  }
  if (hour >= 18 && hour <= 21) {
    return 'Dinner';
  }
  return 'Snack';
}

const Map<String, String> insulinTypeOptions = {
  'Rapid-acting': 'RAPID',
  'Short-acting': 'SHORT',
  'Intermediate-acting': 'INTERMEDIATE',
  'Long-acting': 'LONG',
  'Mixed': 'MIXED',
  // Another medicine; its name goes in productName.
  'Other': 'OTHER',
};

/// The backend keeps productName (the medicine's name) up to 100 characters.
const int insulinProductNameMaxLength = 100;

const Map<String, String> insulinDeliveryOptions = {
  'Pen': 'PEN',
  'Syringe': 'SYRINGE',
  'Pump (bolus)': 'PUMP_BOLUS',
  'Pump (basal)': 'PUMP_BASAL',
  'Other': 'OTHER',
};

const double insulinMaxUnits = 300;

const Map<String, String> activityIntensityOptions = {
  'Light': 'LOW',
  'Moderate': 'MODERATE',
  'Intense': 'HIGH',
};

const Map<String, String> reminderTypeOptions = {
  'Blood Glucose': 'GLUCOSE_CHECK',
  'Medication': 'MEDICATION',
  'Meal': 'MEAL',
  'Appointment': 'APPOINTMENT',
  'Other': 'OTHER',
};

/// Backend value -> screen label, e.g. ('FASTING') -> 'Fasting'.
/// Unknown or missing values fall back to [fallback].
String labelForApiValue(
  Map<String, String> options,
  String? apiValue, {
  String fallback = 'Other',
}) {
  for (final entry in options.entries) {
    if (entry.value == apiValue) {
      return entry.key;
    }
  }

  return fallback;
}
