import 'lab_store.dart';

/// All results of one lab test (e.g. every HbA1c), for the trend view.
class LabTrend {
  LabTrend({required this.code, required this.type, required this.results});

  /// Catalogue code, e.g. "HBA1C".
  final String code;

  /// Null when the catalogue has no such test.
  final LabTestType? type;

  /// Newest first.
  final List<LabResultRecord> results;

  String get name => type?.name ?? code;

  LabResultRecord get latest => results.first;

  /// The result before [latest], or null when there is only one.
  LabResultRecord? get previous => results.length > 1 ? results[1] : null;

  /// latest - previous, when both are in the same unit.
  double? get change {
    final before = previous;
    if (before == null || before.unit != latest.unit) {
      return null;
    }
    return latest.value - before.value;
  }

  /// Oldest first and in the latest result's unit: the points of the chart.
  List<LabResultRecord> get chartPoints => [
        for (final r in results.reversed)
          if (r.unit == latest.unit) r,
      ];

  LabTargetStatus get status => labTargetStatus(latest, type);
}

/// Groups [results] by test. The test measured most recently comes first;
/// tests measured on the same day keep the catalogue order of [types].
List<LabTrend> labTrends(
  List<LabResultRecord> results,
  List<LabTestType> types,
) {
  final byCode = <String, List<LabResultRecord>>{};
  for (final r in results) {
    byCode.putIfAbsent(r.testType, () => []).add(r);
  }

  int catalogueIndex(String code) {
    final i = types.indexWhere((t) => t.code == code);
    return i < 0 ? types.length : i;
  }

  LabTestType? typeOf(String code) {
    for (final t in types) {
      if (t.code == code) {
        return t;
      }
    }
    return null;
  }

  final trends = [
    for (final entry in byCode.entries)
      LabTrend(
        code: entry.key,
        type: typeOf(entry.key),
        results: [...entry.value]
          ..sort((a, b) => b.takenAt.compareTo(a.takenAt)),
      ),
  ];

  DateTime day(DateTime t) => DateTime(t.year, t.month, t.day);
  trends.sort((a, b) {
    final byDay = day(b.latest.takenAt).compareTo(day(a.latest.takenAt));
    if (byDay != 0) {
      return byDay;
    }
    return catalogueIndex(a.code).compareTo(catalogueIndex(b.code));
  });
  return trends;
}

/// "06/10/2026"
String formatLabDate(DateTime value) {
  final day = value.day.toString().padLeft(2, '0');
  final month = value.month.toString().padLeft(2, '0');
  return '$day/$month/${value.year}';
}
