import '../services/api_client.dart';

/// A row of the doctor panel's patient list, from
///   GET /care-team/patients/summary?days=14
/// Without the "glucose" permission the glucose fields are null; without the
/// "alerts" permission [openAlerts] is null. The percentages are also null
/// when the patient has no reading in the period.
class PatientSummary {
  const PatientSummary({
    required this.id,
    required this.firstName,
    required this.lastName,
    this.managed = false,
    this.diabetesType,
    this.targetMin = 70,
    this.targetMax = 180,
    this.canViewGlucose = false,
    this.canReceiveAlerts = false,
    this.lastGlucose,
    this.lastGlucoseAt,
    this.readings,
    this.meanMgdl,
    this.timeInRangePct,
    this.timeBelowRangePct,
    this.timeAboveRangePct,
    this.openAlerts,
    this.needsAttention = false,
  });

  final int id;
  final String firstName;
  final String lastName;
  final bool managed;

  /// TYPE_1, TYPE_2, GESTATIONAL or OTHER.
  final String? diabetesType;
  final int targetMin;
  final int targetMax;
  final bool canViewGlucose;
  final bool canReceiveAlerts;
  final int? lastGlucose;
  final DateTime? lastGlucoseAt;
  final int? readings;
  final double? meanMgdl;
  final double? timeInRangePct;
  final double? timeBelowRangePct;
  final double? timeAboveRangePct;
  final int? openAlerts;

  /// Open alerts, or the consensus targets missed (time in range under 70 %,
  /// below range 4 % or more, above range over 25 %). The backend puts these
  /// patients first.
  final bool needsAttention;

  String get name {
    final full = '$firstName $lastName'.trim();
    return full.isEmpty ? 'Patient #$id' : full;
  }

  String get diabetesLabel => switch (diabetesType) {
        'TYPE_1' => 'Type 1',
        'TYPE_2' => 'Type 2',
        'GESTATIONAL' => 'Gestational',
        'OTHER' => 'Other type',
        _ => 'Type not set',
      };

  bool get hasStats => timeInRangePct != null;

  factory PatientSummary.fromJson(Map<String, dynamic> json) {
    final lastAt = json['lastGlucoseAt'];
    return PatientSummary(
      id: (json['patientId'] as num).toInt(),
      firstName: json['firstName'] as String? ?? '',
      lastName: json['lastName'] as String? ?? '',
      managed: json['managed'] as bool? ?? false,
      diabetesType: json['diabetesType'] as String?,
      targetMin: (json['targetMinMgdl'] as num?)?.toInt() ?? 70,
      targetMax: (json['targetMaxMgdl'] as num?)?.toInt() ?? 180,
      canViewGlucose: json['canViewGlucose'] as bool? ?? false,
      canReceiveAlerts: json['canReceiveAlerts'] as bool? ?? false,
      lastGlucose: (json['lastGlucoseMgdl'] as num?)?.toInt(),
      lastGlucoseAt:
          lastAt is String ? DateTime.tryParse(lastAt)?.toLocal() : null,
      readings: (json['readings'] as num?)?.toInt(),
      meanMgdl: (json['meanMgdl'] as num?)?.toDouble(),
      timeInRangePct: (json['timeInRangePct'] as num?)?.toDouble(),
      timeBelowRangePct: (json['timeBelowRangePct'] as num?)?.toDouble(),
      timeAboveRangePct: (json['timeAboveRangePct'] as num?)?.toDouble(),
      openAlerts: (json['openAlerts'] as num?)?.toInt(),
      needsAttention: json['needsAttention'] as bool? ?? false,
    );
  }
}

class PatientSummaryStore {
  PatientSummaryStore({ApiClient? api}) : _api = api ?? apiClient;

  final ApiClient _api;

  /// The logged-in doctor's (or caregiver's) patients over the last [days]
  /// days (1-90), those who need attention first.
  Future<List<PatientSummary>> load({int days = 14}) async {
    final rows =
        await _api.get('/care-team/patients/summary?days=$days') as List<dynamic>;
    return [
      for (final row in rows) PatientSummary.fromJson(row as Map<String, dynamic>),
    ];
  }
}

final patientSummaryStore = PatientSummaryStore();
