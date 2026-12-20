import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/data/ai_insights_store.dart';
import 'package:gradia/services/api_client.dart';
import 'package:gradia/services/api_exception.dart';
import 'package:gradia/widgets/ai_insights_card.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Shaped like the ai-service patient-summary answer that Spring passes on.
Map<String, dynamic> sampleSummary({bool withPrediction = true}) => {
      'status': 'SUCCESS',
      'patient_id': null,
      'record_count': 11,
      'configured_range': {'low_mg_dl': 70.0, 'high_mg_dl': 180.0},
      'analytics': {
        'glucose_statistics': {
          'count': 12,
          'mean': 142.5,
          'minimum': 64.0,
          'maximum': 231.0,
          'standard_deviation': 38.2,
        },
        'time_in_range': {
          'total_readings': 12,
          'below_range_percentage': 8.33,
          'time_in_range_percentage': 66.67,
          'above_range_percentage': 25.0,
          'lower_bound': 70.0,
          'upper_bound': 180.0,
        },
      },
      'personalized_patterns': {'insights': []},
      'ml_prediction': withPrediction
          ? {
              'status': 'AVAILABLE',
              'result': {'prediction': 'HIGHER', 'confidence': 0.714},
            }
          : {'status': 'MODEL_NOT_AVAILABLE', 'result': null},
      'insight_summary': {
        'status': 'SUCCESS',
        'insight_count': 2,
        'insights': [
          'The average glucose value in the selected logged period was 142.5 mg/dL.',
          '  ',
          'Glucose was higher after evening meals.',
        ],
      },
      'disclaimer': 'Not medical advice.',
    };

class FakeBackend {
  final requests = <http.Request>[];
  int status = 200;
  Map<String, dynamic> body = sampleSummary();

  /// The AI service's reason for a 422 (passed through by Spring).
  String detail422 = 'At least 3 historical glucose readings are required.';

  late final client = MockClient((request) async {
    requests.add(request);

    if (request.headers['Authorization'] != 'Bearer test-token') {
      return _json(401, {'detail': 'Authentication required'});
    }

    if (request.url.path == '/api/v1/ai/patients/7/summary' &&
        request.method == 'GET') {
      if (status == 400) {
        // What the backend answers for a range with too few readings.
        return _json(400, {
          'detail': 'One or more fields are invalid',
          'errors': {
            'from': 'At least 2 glucose readings are needed in this time range',
          },
        });
      }
      if (status == 422) {
        return _json(422, {'detail': detail422});
      }
      if (status != 200) {
        return _json(status, {'detail': 'AI said no ($status)'});
      }
      return _json(200, body);
    }

    return _json(404, {'detail': 'Resource not found'});
  });

  static http.Response _json(int status, Object body) => http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
}

void main() {
  late FakeBackend backend;
  late AiInsightsStore store;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'test-token',
      'access_token_expires_at':
          DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
    });
    backend = FakeBackend();
    store = AiInsightsStore(api: ApiClient(httpClient: backend.client));
  });

  group('AiSummary.fromJson', () {
    test('reads statistics, time in range, prediction and insights', () {
      final s = AiSummary.fromJson(sampleSummary());

      expect(s.recordCount, 11);
      expect(s.mean, 142.5);
      expect(s.minimum, 64.0);
      expect(s.maximum, 231.0);
      expect(s.inRangePercent, 66.67);
      expect(s.belowPercent, 8.33);
      expect(s.abovePercent, 25.0);
      expect(s.hasTimeInRange, isTrue);
      expect(s.prediction!.trend, AiTrendPrediction.higher);
      expect(s.prediction!.label, 'likely higher');
      expect(s.prediction!.confidenceWords, '71% confidence');
      expect(s.prediction!.confidenceText, '71%');
      // Blank insights are dropped.
      expect(s.insights, hasLength(2));
      expect(s.disclaimer, 'Not medical advice.');
    });

    test('no prediction when the model is not available', () {
      final s = AiSummary.fromJson(sampleSummary(withPrediction: false));

      expect(s.prediction, isNull);
    });

    test('an almost empty answer does not throw', () {
      final s = AiSummary.fromJson({'status': 'SUCCESS'});

      expect(s.recordCount, 0);
      expect(s.hasTimeInRange, isFalse);
      expect(s.insights, isEmpty);
      expect(s.rangeLow, 70);
      expect(s.rangeHigh, 180);
    });
  });

  group('AiInsightsStore.summary', () {
    test('asks for the last N days as ISO times', () async {
      final now = DateTime.utc(2026, 11, 22, 12);

      await store.summary(days: 7, patientId: 7, now: now);

      final query = backend.requests.single.url.queryParameters;
      expect(query['to'], '2026-11-22T12:00:00.000Z');
      expect(query['from'], '2026-11-15T12:00:00.000Z');
    });

    test('caps the range at 30 days (backend limit is 31)', () async {
      final now = DateTime.utc(2026, 11, 22, 12);

      await store.summary(days: 90, patientId: 7, now: now);

      final query = backend.requests.single.url.queryParameters;
      expect(query['from'], '2026-10-23T12:00:00.000Z');
    });

    test('passes the backend error on', () async {
      backend.status = 422;

      expect(
        () => store.summary(days: 7, patientId: 7),
        throwsA(isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 422)),
      );
    });
  });

  group('AiInsightsCard', () {
    Future<void> pump(WidgetTester tester, {int days = 7}) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AiInsightsCard(days: days, patientId: 7, store: store),
          ),
        ),
      ));
      await tester.runAsync(() => Future<void>.delayed(
            const Duration(milliseconds: 50),
          ));
      await tester.pump();
    }

    testWidgets('shows time in range, prediction and insights',
        (tester) async {
      await pump(tester);

      expect(find.text('AI Insights'), findsOneWidget);
      expect(find.text('Last 7 days'), findsOneWidget);
      expect(find.text('In range 67%'), findsOneWidget);
      expect(find.text('Low 8%'), findsOneWidget);
      expect(find.text('High 25%'), findsOneWidget);
      expect(find.text('Next reading: likely higher'), findsOneWidget);
      expect(find.textContaining('71% confidence'), findsOneWidget);
      // A family member's card: about "readings", not "your readings".
      expect(
          find.text('More than half of the readings (67%) were in the target '
              'range. The usual goal is more than 70%.'),
          findsOneWidget);
      expect(find.textContaining('8% of readings were low'), findsOneWidget);
      // The service's technical sentences are replaced, not added.
      expect(find.textContaining('average glucose value'), findsNothing);
      expect(find.textContaining('This is not medical advice'), findsOneWidget);
      expect(find.text('Not medical advice.'), findsNothing);
    });

    testWidgets('90-day period is labelled as the last 30 days',
        (tester) async {
      await pump(tester, days: 90);

      expect(find.text('Last 30 days'), findsOneWidget);
    });

    testWidgets('too little data gives a friendly message and a retry',
        (tester) async {
      backend.status = 422;
      await pump(tester);

      expect(find.textContaining('Not enough data for AI insights'),
          findsOneWidget);

      backend.status = 200;
      await tester.tap(find.text('Try again'));
      await tester.runAsync(() => Future<void>.delayed(
            const Duration(milliseconds: 50),
          ));
      await tester.pump();

      expect(find.text('Next reading: likely higher'), findsOneWidget);
      expect(backend.requests, hasLength(2));
    });

    testWidgets('data the AI cannot use is not called "not enough data"',
        (tester) async {
      backend.status = 422;
      backend.detail422 = 'All timestamps must be valid.';
      await pump(tester);

      expect(find.textContaining('Not enough data'), findsNothing);
      expect(
        find.text('AI insights could not be made for this period: '
            'All timestamps must be valid.'),
        findsOneWidget,
      );
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('a rejected range shows the backend reason, not a generic one',
        (tester) async {
      backend.status = 400;
      await pump(tester);

      expect(find.text('At least 2 glucose readings are needed in this time range'),
          findsOneWidget);
      expect(find.text('One or more fields are invalid'), findsNothing);
    });

    testWidgets('AI service down is explained', (tester) async {
      backend.status = 503;
      await pump(tester);

      expect(find.textContaining('not available right now'), findsOneWidget);
    });
  });

  group('plainInsights', () {
    /// What the ai-service sends today (personalized_patterns and the
    /// confidence object), trimmed to the fields the app reads.
    Map<String, dynamic> current({
      double inRange = 79.1,
      double below = 2.3,
      double sd = 40.4,
      String recent = 'LOWER',
      String mealStrength = 'MODERATE',
      String activityStrength = 'WEAK',
    }) =>
        {
          'record_count': 43,
          'configured_range': {'low_mg_dl': 70.0, 'high_mg_dl': 180.0},
          'analytics': {
            'glucose_statistics': {'mean': 154.2, 'standard_deviation': sd},
            'time_in_range': {
              'below_range_percentage': below,
              'time_in_range_percentage': inRange,
              'above_range_percentage': 100 - inRange - below,
            },
          },
          'personalized_patterns': {
            'status': 'SUCCESS',
            'patterns': {
              'recent_glucose': {
                'status': 'SUCCESS',
                'pattern': recent,
                'previous_average_mg_dl': 159.76,
                'recent_average_mg_dl': 148.86,
              },
              'meal_glucose': {
                'status': 'SUCCESS',
                'correlation': 0.68,
                'direction': 'POSITIVE',
                'strength': mealStrength,
              },
              'activity_glucose': {
                'status': 'SUCCESS',
                'correlation': -0.25,
                'direction': 'NEGATIVE',
                'strength': activityStrength,
              },
            },
          },
          'ml_prediction': {
            'status': 'AVAILABLE',
            'result': {
              'prediction': 'STABLE',
              'confidence': {'score': 0.916, 'level': 'HIGH'},
            },
          },
          'insight_summary': {
            'insights': [
              'The standard deviation of the logged glucose values was 40.4 mg/dL.',
            ],
          },
        };

    test('the patient reads everyday words, no statistics terms', () {
      final lines = plainInsights(AiSummary.fromJson(current()));

      expect(lines, [
        'Most of your readings (79%) were in your target range. That meets '
            'the usual goal of more than 70%.',
        'A few of your readings (2%) were low (under 70 mg/dL).',
        'Your readings have come down lately: 149 mg/dL on average, '
            'compared with 160 before.',
        'Meals with more carbs were often followed by higher readings.',
        'When you were more active, readings tended to be a little lower.',
        'Your readings were fairly steady, without big ups and downs.',
      ]);
      for (final line in lines) {
        expect(line, isNot(contains('correlation')));
        expect(line, isNot(contains('standard deviation')));
        expect(line, isNot(contains('probability')));
      }
    });

    test('below the goals it says so and points to the care team', () {
      final lines = plainInsights(AiSummary.fromJson(
          current(inRange: 52, below: 9, sd: 70, recent: 'HIGHER')));

      expect(lines[0], 'More than half of your readings (52%) were in your '
          'target range. The usual goal is more than 70%.');
      expect(lines[1], '9% of your readings were low (under 70 mg/dL). The '
          'usual goal is less than 4%, so talk with your care team about '
          'these lows.');
      expect(lines[2], startsWith('Your readings have gone up lately'));
      expect(lines.last, 'Your readings went up and down a lot. Steadier '
          'readings are safer; ask your care team what could help.');
    });

    test('a weak meal pattern is "sometimes"; a strong activity one has no '
        '"a little"', () {
      final lines = plainInsights(AiSummary.fromJson(
          current(mealStrength: 'WEAK', activityStrength: 'STRONG')));

      expect(lines, contains('Meals with more carbs were sometimes followed '
          'by higher readings.'));
      expect(lines, contains('When you were more active, readings tended to '
          'be lower.'));
    });

    test('for a family member it speaks about "readings"', () {
      final lines =
          plainInsights(AiSummary.fromJson(current()), self: false);

      expect(lines.first, 'Most readings (79%) were in the target range. '
          'That meets the usual goal of more than 70%.');
      expect(lines[1], 'A few readings (2%) were low (under 70 mg/dL).');
      expect(lines.any((l) => l.contains('your')), isFalse);
      expect(lines, contains('When they were more active, readings tended to '
          'be a little lower.'));
    });

    test('the confidence object becomes words', () {
      final s = AiSummary.fromJson(current());

      expect(s.prediction!.label, 'likely about the same');
      expect(s.prediction!.confidenceText, '92%');
      expect(s.prediction!.confidenceWords, 'high confidence');
    });

    test('without any numbers the service sentences are kept', () {
      final s = AiSummary.fromJson({
        'insight_summary': {
          'insights': ['Glucose was higher after evening meals.'],
        },
      });

      expect(plainInsights(s), ['Glucose was higher after evening meals.']);
    });
  });
}
