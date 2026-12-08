import 'dart:math' as math;

import '../services/api_client.dart';
import '../services/api_exception.dart';
import 'activity_store.dart';
import 'alert_store.dart';
import 'care_patients_store.dart';
import 'glucose_store.dart';
import 'insulin_store.dart';
import 'log_store.dart';
import 'meal_store.dart';

/// Glucose statistics of a period against the patient's own target range
/// (the international CGM consensus metrics).
class GlucoseStats {
  const GlucoseStats({
    required this.readings,
    required this.mean,
    required this.min,
    required this.max,
    required this.timeInRangePct,
    required this.timeBelowRangePct,
    required this.timeAboveRangePct,
    required this.cvPct,
  });

  final int readings;
  final double mean;
  final double min;
  final double max;
  final double timeInRangePct;
  final double timeBelowRangePct;
  final double timeAboveRangePct;

  /// Coefficient of variation (variability); null with fewer than 2 readings.
  final double? cvPct;

  /// Glucose management indicator: estimated HbA1c (%) from the mean.
  double get gmiPct => 3.31 + 0.02392 * mean;

  /// null without readings.
  static GlucoseStats? of(
    List<GlucoseRecord> records, {
    required int targetMin,
    required int targetMax,
  }) {
    if (records.isEmpty) return null;
    final values = records.map((r) => r.value).toList();
    final n = values.length;
    final mean = values.reduce((a, b) => a + b) / n;
    final below = values.where((v) => v < targetMin).length;
    final above = values.where((v) => v > targetMax).length;
    double? cv;
    if (n > 1) {
      final variance =
          values.map((v) => (v - mean) * (v - mean)).reduce((a, b) => a + b) /
              (n - 1);
      cv = mean == 0 ? null : 100 * math.sqrt(variance) / mean;
    }
    return GlucoseStats(
      readings: n,
      mean: mean,
      min: values.reduce(math.min),
      max: values.reduce(math.max),
      timeInRangePct: 100 * (n - below - above) / n,
      timeBelowRangePct: 100 * below / n,
      timeAboveRangePct: 100 * above / n,
      cvPct: cv,
    );
  }
}

/// What a doctor sees of one patient for a period. A list is empty when the
/// patient does not share that kind of data (see [patient]'s permissions).
class PatientLogs {
  const PatientLogs({
    this.glucose = const [],
    this.meals = const [],
    this.insulin = const [],
    this.activity = const [],
  });

  /// Newest first.
  final List<GlucoseRecord> glucose;
  final List<MealRecord> meals;
  final List<InsulinRecord> insulin;
  final List<ActivityRecord> activity;
}

/// The web panel's patient detail page:
///   GET   /care-team/patients                 permissions
///   GET   /patients/{id}/overview             age, diabetes, therapy, targets
///   GET   /patients/{id}/{glucose|meal|insulin|activity}-logs?from=&to=
///   GET   /patients/{id}/alerts, PATCH .../alerts/{alertId}
/// Each kind is only asked for with its permission, so a doctor never gets
/// (or causes an audit row for) a refused read.
class PatientDetailStore {
  PatientDetailStore({ApiClient? api})
      : _api = api ?? apiClient,
        _alerts = AlertStore(api: api),
        _glucose = LogStore<GlucoseRecord>(
            resource: 'glucose-logs', fromJson: GlucoseRecord.fromJson, api: api),
        _meals = LogStore<MealRecord>(
            resource: 'meal-logs', fromJson: MealRecord.fromJson, api: api),
        _insulin = LogStore<InsulinRecord>(
            resource: 'insulin-logs', fromJson: InsulinRecord.fromJson, api: api),
        _activity = LogStore<ActivityRecord>(
            resource: 'activity-logs',
            fromJson: ActivityRecord.fromJson,
            api: api);

  final ApiClient _api;
  final AlertStore _alerts;
  final LogStore<GlucoseRecord> _glucose;
  final LogStore<MealRecord> _meals;
  final LogStore<InsulinRecord> _insulin;
  final LogStore<ActivityRecord> _activity;

  /// The patient with their permissions and overview. 404 when they are no
  /// longer on this doctor's list (access ended).
  Future<CarePatient> patient(int patientId) async {
    final members = await _api.get('/care-team/patients') as List<dynamic>;
    final member = members.cast<Map<String, dynamic>>().where(
          (m) => (m['patientId'] as num).toInt() == patientId,
        );
    if (member.isEmpty) {
      throw const ApiException(statusCode: 404, message: 'Patient not found');
    }
    if (member.first['canViewGlucose'] != true) {
      return CarePatient.fromJson(member.first);
    }
    final overview = await _api.get('/patients/$patientId/overview');
    return CarePatient.fromJson(member.first, overview as Map<String, dynamic>);
  }

  /// The logs of the last [days] days that [patient] shares, in parallel.
  Future<PatientLogs> logs(CarePatient patient, {required int days, DateTime? now}) async {
    final to = now ?? DateTime.now();
    final from = to.subtract(Duration(days: days));

    Future<List<T>> fetch<T extends LogRecord>(LogStore<T> store, bool allowed) =>
        allowed
            ? store.fetch(patientId: patient.id, from: from, to: to)
            : Future.value(<T>[]);

    final results = await Future.wait([
      fetch(_glucose, patient.canViewGlucose),
      fetch(_meals, patient.canViewMeals),
      // Insulin is shared as "medications".
      fetch(_insulin, patient.canViewMedications),
      fetch(_activity, patient.canViewActivity),
    ]);
    return PatientLogs(
      glucose: results[0] as List<GlucoseRecord>,
      meals: results[1] as List<MealRecord>,
      insulin: results[2] as List<InsulinRecord>,
      activity: results[3] as List<ActivityRecord>,
    );
  }

  /// Open alerts first, then the rest, newest first within each.
  Future<List<PatientAlert>> alerts(CarePatient patient) async {
    if (!patient.canReceiveAlerts) return const [];
    final all = await _alerts.alertsOf(patient.id);
    return [
      ...all.where((a) => a.status == PatientAlert.open),
      ...all.where((a) => a.status != PatientAlert.open),
    ];
  }

  /// ACKNOWLEDGED ("seen") or RESOLVED.
  Future<PatientAlert> changeAlertStatus(int patientId, int alertId, String status) =>
      _alerts.changeStatus(patientId, alertId, status);
}

final patientDetailStore = PatientDetailStore();
