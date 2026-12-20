import '../services/api_client.dart';
import '../services/auth_service.dart';

/// The glucose trend the AI model expects next (ai-service
/// future_target_builder: LOWER, STABLE or HIGHER).
class AiTrendPrediction {
  static const String lower = 'LOWER';
  static const String stable = 'STABLE';
  static const String higher = 'HIGHER';

  final String trend;

  /// 0..1, or null when the service sends none.
  final double? confidence;

  /// The service's own wording of [confidence]: LOW, MEDIUM or HIGH.
  final String? confidenceLevel;

  const AiTrendPrediction({
    required this.trend,
    this.confidence,
    this.confidenceLevel,
  });

  /// "likely higher" ("Next reading: likely higher").
  String get label => switch (trend) {
        lower => 'likely lower',
        higher => 'likely higher',
        stable => 'likely about the same',
        _ => trend.toLowerCase(),
      };

  /// "high confidence", or "72% confidence" when only a number is sent.
  String? get confidenceWords {
    final level = confidenceLevel?.toLowerCase();
    if (level != null && level.isNotEmpty) {
      return '$level confidence';
    }
    final percent = confidenceText;
    return percent == null ? null : '$percent confidence';
  }

  /// "72%" or null.
  String? get confidenceText {
    final c = confidence;
    if (c == null) {
      return null;
    }
    final percent = c <= 1 ? c * 100 : c;
    return '${percent.round()}%';
  }
}

/// Answer of GET /api/v1/ai/patients/{id}/summary (the ai-service
/// patient-summary object, passed through unchanged by Spring):
///   { "record_count": 12,
///     "configured_range": {"low_mg_dl": 70, "high_mg_dl": 180},
///     "analytics": {
///       "glucose_statistics": {"mean", "minimum", "maximum", "standard_deviation"},
///       "time_in_range": {"below_range_percentage", "time_in_range_percentage",
///                         "above_range_percentage"} },
///     "ml_prediction": {"status": "AVAILABLE", "result": {"prediction": "STABLE",
///                                                       "confidence": 0.71}},
///     "insight_summary": {"insights": ["...", "..."]},
///     "disclaimer": "..." }
/// Newer services also send "personalized_patterns" (see [AiPattern]) and
/// "confidence" as {"score": 0.91, "level": "HIGH"}.
/// Every field is read defensively: a missing one is null or empty.
class AiSummary {
  final int recordCount;
  final double? mean;
  final double? minimum;
  final double? maximum;
  final double? standardDeviation;
  final double? belowPercent;
  final double? inRangePercent;
  final double? abovePercent;
  final double rangeLow;
  final double rangeHigh;
  final List<String> insights;
  final AiTrendPrediction? prediction;
  final String? disclaimer;

  /// Recent average compared with the period before.
  final AiRecentPattern? recent;

  /// How carbohydrates and activity went together with glucose.
  final AiPattern? meals;
  final AiPattern? activity;

  const AiSummary({
    required this.recordCount,
    this.mean,
    this.minimum,
    this.maximum,
    this.standardDeviation,
    this.belowPercent,
    this.inRangePercent,
    this.abovePercent,
    this.rangeLow = 70,
    this.rangeHigh = 180,
    this.insights = const [],
    this.prediction,
    this.disclaimer,
    this.recent,
    this.meals,
    this.activity,
  });

  /// Coefficient of variation in %, a measure of ups and downs.
  double? get variabilityPercent {
    final m = mean;
    final sd = standardDeviation;
    if (m == null || sd == null || m <= 0) {
      return null;
    }
    return sd / m * 100;
  }

  bool get hasTimeInRange =>
      belowPercent != null && inRangePercent != null && abovePercent != null;

  factory AiSummary.fromJson(Map<String, dynamic> json) {
    final analytics = _map(json['analytics']);
    final stats = _map(analytics['glucose_statistics']);
    final tir = _map(analytics['time_in_range']);
    final range = _map(json['configured_range']);
    final insightSummary = _map(json['insight_summary']);
    final ml = _map(json['ml_prediction']);
    final result = _map(ml['result']);

    final patterns = _map(_map(json['personalized_patterns'])['patterns']);

    AiTrendPrediction? prediction;
    final trend = result['prediction'];
    if (ml['status'] == 'AVAILABLE' && trend is String && trend.isNotEmpty) {
      final confidence = result['confidence'];
      final confidenceMap = _map(confidence);
      prediction = AiTrendPrediction(
        trend: trend,
        confidence: _number(confidence) ?? _number(confidenceMap['score']),
        confidenceLevel: confidenceMap['level'] as String?,
      );
    }

    return AiSummary(
      recordCount: _number(json['record_count'])?.toInt() ?? 0,
      mean: _number(stats['mean']),
      minimum: _number(stats['minimum']),
      maximum: _number(stats['maximum']),
      standardDeviation: _number(stats['standard_deviation']),
      belowPercent: _number(tir['below_range_percentage']),
      inRangePercent: _number(tir['time_in_range_percentage']),
      abovePercent: _number(tir['above_range_percentage']),
      rangeLow: _number(range['low_mg_dl']) ?? 70,
      rangeHigh: _number(range['high_mg_dl']) ?? 180,
      insights: [
        for (final item in insightSummary['insights'] as List<dynamic>? ?? const [])
          if (item is String && item.trim().isNotEmpty) item.trim(),
      ],
      prediction: prediction,
      disclaimer: json['disclaimer'] as String?,
      recent: AiRecentPattern.fromJson(_map(patterns['recent_glucose'])),
      meals: AiPattern.fromJson(_map(patterns['meal_glucose'])),
      activity: AiPattern.fromJson(_map(patterns['activity_glucose'])),
    );
  }

  static Map<String, dynamic> _map(Object? value) =>
      value is Map<String, dynamic> ? value : const {};

  static double? _number(Object? value) =>
      value is num ? value.toDouble() : null;
}

/// An association the service found between glucose and another log
/// ("meal_glucose", "activity_glucose"): POSITIVE means glucose was higher
/// when the other value was higher; strength WEAK, MODERATE or STRONG.
class AiPattern {
  const AiPattern({required this.direction, required this.strength});

  final String direction;
  final String strength;

  bool get isPositive => direction == 'POSITIVE';
  bool get isNegative => direction == 'NEGATIVE';
  bool get isWeak => strength == 'WEAK';

  /// Null unless the service found one (status SUCCESS and a direction).
  static AiPattern? fromJson(Map<String, dynamic> json) {
    final direction = json['direction'];
    if (json['status'] != 'SUCCESS' || direction is! String) {
      return null;
    }
    return AiPattern(
      direction: direction,
      strength: json['strength'] as String? ?? '',
    );
  }
}

/// "recent_glucose": the average of the more recent half of the period
/// against the half before. pattern LOWER, HIGHER or STABLE.
class AiRecentPattern {
  const AiRecentPattern({
    required this.pattern,
    required this.previousAverage,
    required this.recentAverage,
  });

  final String pattern;
  final double previousAverage;
  final double recentAverage;

  static AiRecentPattern? fromJson(Map<String, dynamic> json) {
    final pattern = json['pattern'];
    final before = AiSummary._number(json['previous_average_mg_dl']);
    final now = AiSummary._number(json['recent_average_mg_dl']);
    if (json['status'] != 'SUCCESS' ||
        pattern is! String ||
        before == null ||
        now == null) {
      return null;
    }
    return AiRecentPattern(
      pattern: pattern,
      previousAverage: before,
      recentAverage: now,
    );
  }
}

/// Usual goals of the international consensus on time in range
/// (Battelino et al., Diabetes Care 2019) for most adults with diabetes.
const double tirGoalPercent = 70;
const double lowGoalPercent = 4;
const double variabilityGoalPercent = 36;

/// The summary in everyday words, built from its numbers (the service's own
/// sentences speak of standard deviations and correlations). [self] = the
/// patient reads about themselves ("your readings"); otherwise a caregiver
/// or family member reads about the patient ("readings").
/// Falls back to the service's sentences when it sent none of the numbers.
List<String> plainInsights(AiSummary s, {bool self = true}) {
  final your = self ? 'your ' : '';
  final readings = self ? 'Your readings' : 'Readings';
  final careTeam = self ? 'your care team' : 'the care team';
  String n(double v) => v.round().toString();
  final low = n(s.rangeLow);
  final lines = <String>[];

  final inRange = s.inRangePercent;
  if (inRange != null) {
    final ofThe = self ? 'of your' : 'of the';
    final share = inRange >= tirGoalPercent
        ? (self ? 'Most of your readings' : 'Most readings')
        : inRange >= 50
            ? 'More than half $ofThe readings'
            : 'Less than half $ofThe readings';
    final target = self ? 'your target range' : 'the target range';
    lines.add(inRange >= tirGoalPercent
        ? '$share (${n(inRange)}%) were in $target. That meets the usual '
            'goal of more than ${n(tirGoalPercent)}%.'
        : '$share (${n(inRange)}%) were in $target. The usual goal is more '
            'than ${n(tirGoalPercent)}%.');
  }

  final below = s.belowPercent;
  if (below != null && below > 0) {
    lines.add(below > lowGoalPercent
        ? '${n(below)}% of ${your}readings were low (under $low mg/dL). The '
            'usual goal is less than ${n(lowGoalPercent)}%, so talk with '
            '$careTeam about these lows.'
        : 'A few ${self ? 'of your ' : ''}readings '
            '(${below < 1 ? 'under 1' : n(below)}%) were low '
            '(under $low mg/dL).');
  }

  final recent = s.recent;
  if (recent != null) {
    final now = n(recent.recentAverage);
    final before = n(recent.previousAverage);
    lines.add(switch (recent.pattern) {
      'LOWER' => '$readings have come down lately: $now mg/dL on average, '
          'compared with $before before.',
      'HIGHER' => '$readings have gone up lately: $now mg/dL on average, '
          'compared with $before before.',
      _ => '$readings have stayed about the same lately (around $now mg/dL '
          'on average).',
    });
  }

  final meals = s.meals;
  if (meals != null && meals.isPositive) {
    lines.add(
      'Meals with more carbs were ${meals.isWeak ? 'sometimes' : 'often'} '
      'followed by higher readings.',
    );
  }

  final activity = s.activity;
  if (activity != null && activity.isNegative) {
    lines.add(
      'When ${self ? 'you were' : 'they were'} more active, readings tended '
      'to be ${activity.isWeak ? 'a little ' : ''}lower.',
    );
  }

  final cv = s.variabilityPercent;
  if (cv != null) {
    lines.add(cv > variabilityGoalPercent
        ? '$readings went up and down a lot. Steadier readings are safer; '
            'ask $careTeam what could help.'
        : '$readings were fairly steady, without big ups and downs.');
  }

  return lines.isEmpty ? s.insights : lines;
}

/// AI analyses of a patient's logs:
///   GET /api/v1/ai/patients/{patientId}/summary?from=&to=
/// The backend covers at most 31 days per request.
class AiInsightsStore {
  AiInsightsStore({ApiClient? api}) : _api = api ?? apiClient;

  final ApiClient _api;

  /// The backend rejects ranges longer than 31 days.
  static const int maxDays = 30;

  /// Summary of the last [days] days (capped at [maxDays]) of the
  /// logged-in patient, or of [patientId] for a care team member.
  Future<AiSummary> summary({
    required int days,
    int? patientId,
    DateTime? now,
  }) async {
    final id = patientId ?? authService.currentUser?.id;

    if (id == null) {
      throw StateError('No logged-in user.');
    }

    final to = (now ?? DateTime.now()).toUtc();
    final from = to.subtract(Duration(days: days.clamp(1, maxDays)));

    final query = 'from=${Uri.encodeQueryComponent(from.toIso8601String())}'
        '&to=${Uri.encodeQueryComponent(to.toIso8601String())}';

    final json = await _api.get('/ai/patients/$id/summary?$query');

    return AiSummary.fromJson(json as Map<String, dynamic>);
  }
}

final aiInsightsStore = AiInsightsStore();
