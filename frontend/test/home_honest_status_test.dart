import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/data/alert_store.dart';
import 'package:gradia/data/glucose_store.dart';
import 'package:gradia/data/glucose_targets.dart';
import 'package:gradia/services/api_client.dart';
import 'package:gradia/services/token_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// The home screen must not call readings "in range" when the latest one is
/// not, and must say when that reading was taken.
void main() {
  GlucoseRecord reading(double value) => GlucoseRecord(
        id: 1,
        value: value,
        dateTime: DateTime(2026, 12, 26, 1, 49),
        measurementTime: 'Fasting',
      );

  String text(double value) =>
      noOpenAlertsText(reading(value), glucoseReadingStatus(value));

  test('no open alert: the text follows the latest reading', () {
    expect(text(110), 'No open alerts. Your latest reading was in range.');
    expect(text(48),
        'No new alerts, but your latest reading (48 mg/dL) was very low.');
    expect(text(260),
        'No new alerts, but your latest reading (260 mg/dL) was very high.');
  });

  test('without a reading nothing is called in range', () {
    expect(noOpenAlertsText(null, null), isNot(contains('range')));
  });

  test('the age of the latest reading', () {
    final now = DateTime(2026, 12, 26, 9);
    String age(DateTime time) => glucoseReadingAge(time, now: now);

    expect(age(DateTime(2026, 12, 26, 1, 49)), '01:49');
    expect(age(DateTime(2026, 12, 25, 23, 59)), 'Yesterday');
    expect(age(DateTime(2026, 12, 22, 18, 54)), '22/12');
  });

  test('marking an alert as seen tells the home screen', () async {
    FlutterSecureStorage.setMockInitialValues({});
    await TokenStorage.save(
      token: 'test-token',
      expiresInSeconds: 3600,
      userJson: jsonEncode({'id': 7, 'role': 'PATIENT'}),
    );
    final store = AlertStore(
      api: ApiClient(
        httpClient: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'id': 40,
              'patientId': 7,
              'alertType': 'URGENT_LOW',
              'severity': 'CRITICAL',
              'valueMgdl': 48,
              'message': 'Urgent low glucose: 48 mg/dL',
              'status': 'ACKNOWLEDGED',
              'triggeredAt': '2026-12-26T01:50:30Z',
            }),
            200,
            headers: {'content-type': 'application/json'},
          ),
        ),
      ),
    );
    var told = 0;
    store.changes.addListener(() => told++);

    await store.changeStatus(7, 40, PatientAlert.acknowledged);
    expect(told, 1);
  });
}
