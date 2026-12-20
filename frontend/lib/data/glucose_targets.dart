import 'package:flutter/material.dart';

import '../services/api_client.dart';
import '../services/api_exception.dart';

/// Where a glucose reading stands against the patient's target range.
enum GlucoseReadingStatus { veryLow, low, inRange, high, veryHigh }

/// Below this a low is urgent, above [veryHighMgdl] a high is (the defaults of
/// patient_profiles, the same as the alert sheet's offline fallback).
const int veryLowMgdl = 54;
const int veryHighMgdl = 250;

/// Against the patient's target range [min]..[max]. The ends count like the
/// alerts count them (defaultAlertTypeFor: 70 is low, 180 is high), so with
/// the default range the card never says "In range" for a reading that raised
/// an alert.
GlucoseReadingStatus glucoseReadingStatus(num value, {int min = 70, int max = 180}) {
  if (value <= veryLowMgdl) {
    return GlucoseReadingStatus.veryLow;
  }
  if (value <= min) {
    return GlucoseReadingStatus.low;
  }
  if (value >= veryHighMgdl) {
    return GlucoseReadingStatus.veryHigh;
  }
  if (value >= max) {
    return GlucoseReadingStatus.high;
  }
  return GlucoseReadingStatus.inRange;
}

String glucoseStatusLabel(GlucoseReadingStatus status) => switch (status) {
      GlucoseReadingStatus.veryLow => 'Very low',
      GlucoseReadingStatus.low => 'Low',
      GlucoseReadingStatus.inRange => 'In range',
      GlucoseReadingStatus.high => 'High',
      GlucoseReadingStatus.veryHigh => 'Very high',
    };

/// Red for the urgent ends, orange for low / high, green in range: the
/// colours of the alerts.
Color glucoseReadingStatusColor(GlucoseReadingStatus status) => switch (status) {
      GlucoseReadingStatus.veryLow || GlucoseReadingStatus.veryHigh => const Color(0xFFE85D75),
      GlucoseReadingStatus.low || GlucoseReadingStatus.high => const Color(0xFFF0A126),
      GlucoseReadingStatus.inRange => const Color(0xFF35B779),
    };

/// The logged-in patient's own target range (GET /patients/{id}/overview,
/// targetMinMgdl / targetMaxMgdl). Until it is read, or if it cannot be,
/// the default 70–180 mg/dL applies.
class GlucoseTargetStore extends ChangeNotifier {
  GlucoseTargetStore({ApiClient? api}) : _api = api ?? apiClient;

  final ApiClient _api;

  int min = 70;
  int max = 180;

  Future<void> load(int patientId) async {
    try {
      final json = await _api.get('/patients/$patientId/overview');
      if (json is Map<String, dynamic>) {
        final newMin = (json['targetMinMgdl'] as num?)?.toInt();
        final newMax = (json['targetMaxMgdl'] as num?)?.toInt();
        if (newMin != null && newMax != null && newMin < newMax) {
          min = newMin;
          max = newMax;
          notifyListeners();
        }
      }
    } on ApiException {
      // Keep the defaults: the card still shows a status.
    }
  }

  GlucoseReadingStatus statusOf(num value) =>
      glucoseReadingStatus(value, min: min, max: max);
}

final glucoseTargets = GlucoseTargetStore();
