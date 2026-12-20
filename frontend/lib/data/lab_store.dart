import 'package:flutter/foundation.dart';

import '../services/api_client.dart';
import '../services/auth_service.dart';
import 'log_store.dart';

/// One test of the backend's catalogue (GET /lab-test-types).
class LabTestType {
  const LabTestType({
    required this.code,
    required this.name,
    required this.unit,
    this.targetMin,
    this.targetMax,
  });

  /// e.g. "LDL"
  final String code;

  /// English display name, e.g. "LDL cholesterol".
  final String name;

  /// The only unit the backend accepts for it, e.g. "mg/dL".
  final String unit;
  final double? targetMin;
  final double? targetMax;

  factory LabTestType.fromJson(Map<String, dynamic> json) => LabTestType(
        code: json['code'] as String,
        name: json['displayNameEn'] as String? ??
            json['displayNameTr'] as String? ??
            json['code'] as String,
        unit: json['defaultUnit'] as String? ?? '',
        targetMin: parseApiDecimal(json['targetMin']),
        targetMax: parseApiDecimal(json['targetMax']),
      );
}

/// A saved lab value (LabResultResponse).
class LabResultRecord {
  const LabResultRecord({
    required this.id,
    required this.testType,
    required this.value,
    required this.unit,
    required this.takenAt,
    this.notes,
  });

  final int id;
  final String testType;
  final double value;
  final String unit;
  final DateTime takenAt;
  final String? notes;

  factory LabResultRecord.fromJson(Map<String, dynamic> json) =>
      LabResultRecord(
        id: (json['id'] as num).toInt(),
        testType: json['testType'] as String,
        value: parseApiDecimal(json['value']) ?? 0,
        unit: json['unit'] as String? ?? '',
        takenAt: parseApiTime(json['takenAt']),
        notes: json['notes'] as String?,
      );
}

/// An uploaded lab report file, without its bytes (LabDocumentResponse).
class LabDocumentRecord {
  const LabDocumentRecord({
    required this.id,
    required this.fileName,
    required this.contentType,
    required this.sizeBytes,
    required this.createdAt,
    this.takenAt,
  });

  final int id;
  final String fileName;
  final String contentType;
  final int sizeBytes;
  final DateTime createdAt;
  final DateTime? takenAt;

  bool get isPdf => contentType == 'application/pdf';

  factory LabDocumentRecord.fromJson(Map<String, dynamic> json) =>
      LabDocumentRecord(
        id: (json['id'] as num).toInt(),
        fileName: json['fileName'] as String? ?? 'lab-report',
        contentType: json['contentType'] as String? ?? '',
        sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
        createdAt: parseApiTime(json['createdAt']),
        takenAt: json['takenAt'] == null ? null : parseApiTime(json['takenAt']),
      );
}

/// Whether a value is inside the catalogue's general target range.
enum LabTargetStatus { inRange, low, high, unknown }

LabTargetStatus labTargetStatus(LabResultRecord r, LabTestType? type) {
  if (type == null ||
      r.unit != type.unit ||
      (type.targetMin == null && type.targetMax == null)) {
    return LabTargetStatus.unknown;
  }
  if (type.targetMin != null && r.value < type.targetMin!) {
    return LabTargetStatus.low;
  }
  if (type.targetMax != null && r.value > type.targetMax!) {
    return LabTargetStatus.high;
  }
  return LabTargetStatus.inRange;
}

/// A patient's lab results and lab report files:
///   /api/v1/lab-test-types
///   /api/v1/patients/{id}/lab-results
///   /api/v1/patients/{id}/lab-documents
/// [patientId] reads another patient's (a doctor with the patient's
/// "reports" permission, web panel); default: the logged-in patient.
class LabStore extends ChangeNotifier {
  LabStore({ApiClient? api, this.patientId}) : _api = api ?? apiClient;

  final ApiClient _api;
  final int? patientId;

  List<LabTestType> types = const [];
  List<LabResultRecord> results = const [];
  List<LabDocumentRecord> documents = const [];

  String get _base {
    if (patientId != null) {
      return '/patients/$patientId';
    }
    final user = authService.currentUser;
    if (user == null) {
      throw StateError('No logged-in user.');
    }
    return '/patients/${user.id}';
  }

  LabTestType? typeOf(String code) {
    for (final t in types) {
      if (t.code == code) {
        return t;
      }
    }
    return null;
  }

  /// The catalogue (once), the results of the last year and the files.
  Future<void> load() async {
    if (types.isEmpty) {
      final json = await _api.get('/lab-test-types') as List<dynamic>;
      types = [
        for (final t in json) LabTestType.fromJson(t as Map<String, dynamic>),
      ];
    }
    results = await _pages(
      '$_base/lab-results',
      LabResultRecord.fromJson,
    );
    documents = await _pages(
      '$_base/lab-documents',
      LabDocumentRecord.fromJson,
    );
    notifyListeners();
  }

  /// The backend allows at most 100 items per page for clinical lists.
  Future<List<T>> _pages<T>(
    String path,
    T Function(Map<String, dynamic>) fromJson,
  ) async {
    final items = <T>[];
    var page = 0;
    var totalPages = 1;
    while (page < totalPages) {
      final json =
          await _api.get('$path?page=$page&size=100') as Map<String, dynamic>;
      for (final item in json['items'] as List<dynamic>) {
        items.add(fromJson(item as Map<String, dynamic>));
      }
      totalPages = (json['totalPages'] as num).toInt();
      page++;
    }
    return items;
  }

  /// POST one value; [unit] is left out, so the backend uses the catalogue's.
  Future<LabResultRecord> addResult({
    required String testType,
    required double value,
    required DateTime takenAt,
    required String clientUuid,
    String? notes,
  }) async {
    final json = await _api.post('$_base/lab-results', body: {
      'testType': testType,
      'value': value,
      'takenAt': takenAt.toUtc().toIso8601String(),
      if (notes != null && notes.isNotEmpty) 'notes': notes,
      'clientUuid': clientUuid,
    });
    final saved = LabResultRecord.fromJson(json as Map<String, dynamic>);
    results = [...results.where((r) => r.id != saved.id), saved]
      ..sort((a, b) => b.takenAt.compareTo(a.takenAt));
    notifyListeners();
    return saved;
  }

  Future<void> deleteResult(int id) async {
    await _api.delete('$_base/lab-results/$id');
    results = results.where((r) => r.id != id).toList();
    notifyListeners();
  }

  /// Uploads a PDF / JPG / PNG (at most 10 MB).
  Future<LabDocumentRecord> uploadDocument({
    required Uint8List bytes,
    required String fileName,
    DateTime? takenAt,
  }) async {
    final query = takenAt == null
        ? ''
        : '?takenAt=${Uri.encodeQueryComponent(takenAt.toUtc().toIso8601String())}';
    final json = await _api.postFile(
      '$_base/lab-documents$query',
      field: 'file',
      bytes: bytes,
      filename: fileName,
    );
    final saved = LabDocumentRecord.fromJson(json as Map<String, dynamic>);
    documents = [saved, ...documents.where((d) => d.id != saved.id)];
    notifyListeners();
    return saved;
  }

  Future<Uint8List> downloadDocument(int id) =>
      _api.getBytes('$_base/lab-documents/$id/file');

  Future<void> deleteDocument(int id) async {
    await _api.delete('$_base/lab-documents/$id');
    documents = documents.where((d) => d.id != id).toList();
    notifyListeners();
  }

  /// Called on logout so the next user does not see these.
  void clear() {
    results = const [];
    documents = const [];
    notifyListeners();
  }
}

final labStore = LabStore();
