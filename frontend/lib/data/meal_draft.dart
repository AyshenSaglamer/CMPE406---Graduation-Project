import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The meal form as it was when the camera or gallery opened. A phone with
/// little memory may close the app while the camera is in front; the form is
/// then opened again with this and the photo (see meal_photo_recovery.dart).
class MealDraft {
  const MealDraft({
    required this.userId,
    required this.savedAt,
    required this.mealType,
    required this.eatenAt,
    this.patientId,
    this.patientName,
    this.description = '',
    this.carbs = '',
    this.carbsEstimated = false,
    this.kcalEstimate,
    this.proteinEstimate,
    this.fatEstimate,
    this.fromPhoto = false,
    this.aiConfidence,
    this.aiFeedback = const [],
    this.typedFoods = const [],
  });

  /// Who was logged in; the draft is never shown to another account.
  final int userId;
  final DateTime savedAt;

  final int? patientId;
  final String? patientName;
  final String mealType;
  final DateTime eatenAt;
  final String description;
  final String carbs;
  final bool carbsEstimated;
  final double? kcalEstimate;
  final double? proteinEstimate;
  final double? fatEstimate;
  final bool fromPhoto;
  final double? aiConfidence;
  final List<Map<String, dynamic>> aiFeedback;

  /// Foods already typed on the photo screen.
  final List<String> typedFoods;

  Map<String, dynamic> toJson() => {
        'userId': userId,
        'savedAt': savedAt.toIso8601String(),
        'patientId': patientId,
        'patientName': patientName,
        'mealType': mealType,
        'eatenAt': eatenAt.toIso8601String(),
        'description': description,
        'carbs': carbs,
        'carbsEstimated': carbsEstimated,
        'kcalEstimate': kcalEstimate,
        'proteinEstimate': proteinEstimate,
        'fatEstimate': fatEstimate,
        'fromPhoto': fromPhoto,
        'aiConfidence': aiConfidence,
        'aiFeedback': aiFeedback,
        'typedFoods': typedFoods,
      };

  factory MealDraft.fromJson(Map<String, dynamic> json) => MealDraft(
        userId: json['userId'] as int,
        savedAt: DateTime.parse(json['savedAt'] as String),
        patientId: json['patientId'] as int?,
        patientName: json['patientName'] as String?,
        mealType: json['mealType'] as String,
        eatenAt: DateTime.parse(json['eatenAt'] as String),
        description: json['description'] as String,
        carbs: json['carbs'] as String,
        carbsEstimated: json['carbsEstimated'] as bool,
        kcalEstimate: (json['kcalEstimate'] as num?)?.toDouble(),
        proteinEstimate: (json['proteinEstimate'] as num?)?.toDouble(),
        fatEstimate: (json['fatEstimate'] as num?)?.toDouble(),
        fromPhoto: json['fromPhoto'] as bool,
        aiConfidence: (json['aiConfidence'] as num?)?.toDouble(),
        aiFeedback: (json['aiFeedback'] as List).cast<Map<String, dynamic>>(),
        typedFoods: (json['typedFoods'] as List).cast<String>(),
      );
}

/// Keeps one [MealDraft] in secure storage (it is health data), only while the
/// camera or gallery is open. A storage error never stops the photo: the
/// worst case is what happened without a draft.
class MealDraftStorage {
  MealDraftStorage._();

  static const _storage = FlutterSecureStorage();
  static const _key = 'meal_draft';

  static Future<void> save(MealDraft draft) async {
    try {
      await _storage.write(key: _key, value: jsonEncode(draft.toJson()));
    } catch (_) {}
  }

  static Future<void> clear() async {
    try {
      await _storage.delete(key: _key);
    } catch (_) {}
  }

  /// The saved draft, removed from the storage; null when there is none.
  static Future<MealDraft?> take() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null) {
        return null;
      }
      await _storage.delete(key: _key);
      return MealDraft.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }
}
