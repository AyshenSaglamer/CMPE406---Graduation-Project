import '../services/api_client.dart';
import 'log_store.dart' show parseApiTime;

/// A doctor's note to a patient. Mirrors the backend RecommendationResponse:
///   { "id": 70, "patientId": 5, "clinicianId": 2, "clinicianFirstName": "Elif",
///     "clinicianLastName": "Kaya", "message": "...",
///     "createdAt": "2026-12-03T09:00:00Z", "readAt": null }
class Recommendation {
  const Recommendation({
    required this.id,
    required this.patientId,
    required this.clinicianId,
    required this.clinicianFirstName,
    required this.clinicianLastName,
    required this.message,
    required this.createdAt,
    this.readAt,
  });

  final int id;
  final int patientId;
  final int clinicianId;
  final String clinicianFirstName;
  final String clinicianLastName;
  final String message;
  final DateTime createdAt;

  /// When the patient first opened it; null = unread.
  final DateTime? readAt;

  bool get isRead => readAt != null;

  String get doctorName => 'Dr. $clinicianFirstName $clinicianLastName'.trim();

  factory Recommendation.fromJson(Map<String, dynamic> json) {
    return Recommendation(
      id: (json['id'] as num).toInt(),
      patientId: (json['patientId'] as num).toInt(),
      clinicianId: (json['clinicianId'] as num).toInt(),
      clinicianFirstName: json['clinicianFirstName'] as String? ?? '',
      clinicianLastName: json['clinicianLastName'] as String? ?? '',
      message: json['message'] as String,
      createdAt: parseApiTime(json['createdAt']),
      readAt: json['readAt'] == null ? null : parseApiTime(json['readAt']),
    );
  }
}

/// A doctor's notes to a patient:
///   GET  /patients/{id}/recommendations           the patient, or a doctor on their care team
///   POST /patients/{id}/recommendations           a doctor on the care team
///   POST /patients/{id}/recommendations/{nid}/read  the patient
class RecommendationStore {
  RecommendationStore({ApiClient? api}) : _api = api ?? apiClient;

  final ApiClient _api;

  /// The backend allows at most 200 items per page.
  static const int pageSize = 200;

  /// Newest first (the first page: the latest [pageSize] notes).
  Future<List<Recommendation>> list(int patientId) async {
    final json = await _api.get(
      '/patients/$patientId/recommendations?page=0&size=$pageSize',
    ) as Map<String, dynamic>;
    return [
      for (final item in json['items'] as List<dynamic>)
        Recommendation.fromJson(item as Map<String, dynamic>),
    ];
  }

  Future<Recommendation> create(int patientId, String message) async {
    final json = await _api.post(
      '/patients/$patientId/recommendations',
      body: {'message': message},
    );
    return Recommendation.fromJson(json as Map<String, dynamic>);
  }

  Future<Recommendation> markRead(int patientId, int id) async {
    final json =
        await _api.post('/patients/$patientId/recommendations/$id/read');
    return Recommendation.fromJson(json as Map<String, dynamic>);
  }
}

final recommendationStore = RecommendationStore();
