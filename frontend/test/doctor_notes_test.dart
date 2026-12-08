import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/data/recommendation_store.dart';
import 'package:gradia/screens/doctor_notes_screen.dart';
import 'package:gradia/services/api_client.dart';
import 'package:gradia/services/token_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final now = DateTime.now();

Map<String, dynamic> note(int id, String message, {bool read = false, int daysAgo = 0}) => {
      'id': id, 'patientId': 5, 'clinicianId': 2,
      'clinicianFirstName': 'Elif', 'clinicianLastName': 'Kaya',
      'message': message,
      'createdAt': now.subtract(Duration(days: daysAgo)).toUtc().toIso8601String(),
      'readAt': read ? now.toUtc().toIso8601String() : null,
    };

void main() {
  late List<Map<String, dynamic>> notes;
  late List<String> marked;
  late int status;
  late RecommendationStore store;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await TokenStorage.save(
      token: 'token-5',
      expiresInSeconds: 3600,
      userJson: jsonEncode({
        'id': 5, 'firstName': 'Pia', 'lastName': 'Demir',
        'email': 'pia@example.com', 'role': 'PATIENT',
      }),
    );
    notes = [
      note(71, 'Check before driving.'),
      note(70, 'Walk 20 minutes after dinner.', read: true, daysAgo: 3),
    ];
    marked = [];
    status = 200;

    http.Response json(int code, Object body) => http.Response.bytes(
          utf8.encode(jsonEncode(body)),
          code,
          headers: {'content-type': 'application/json'},
        );

    store = RecommendationStore(
      api: ApiClient(
        httpClient: MockClient((request) async {
          final path = request.url.path.replaceFirst('/api/v1', '');
          if (status != 200) {
            return json(status, {'status': status, 'detail': 'Server is down'});
          }
          final read = RegExp(r'^/patients/5/recommendations/(\d+)/read$').firstMatch(path);
          if (request.method == 'POST' && read != null) {
            final id = int.parse(read.group(1)!);
            marked.add('$id');
            final n = notes.firstWhere((n) => n['id'] == id);
            n['readAt'] = now.toUtc().toIso8601String();
            return json(200, n);
          }
          if (path == '/patients/5/recommendations') {
            return json(200, {
              'items': notes, 'page': 0, 'size': 200,
              'totalElements': notes.length, 'totalPages': 1,
            });
          }
          return json(404, {'status': 404, 'detail': 'Not found'});
        }),
      ),
    );
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: DoctorNotesScreen(store: store, patientId: 5),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the notes newest first and marks the unread one as read',
      (tester) async {
    await pump(tester);

    expect(find.text('Check before driving.'), findsOneWidget);
    expect(find.text('Walk 20 minutes after dinner.'), findsOneWidget);
    expect(find.text('Dr. Elif Kaya'), findsNWidgets(2));
    final first = tester.getTopLeft(find.text('Check before driving.'));
    final second = tester.getTopLeft(find.text('Walk 20 minutes after dinner.'));
    expect(first.dy, lessThan(second.dy));

    // Only the unread note is marked, and it still says New on this visit.
    expect(marked, ['71']);
    expect(find.text('New'), findsOneWidget);
  });

  testWidgets('a second visit has nothing new and marks nothing',
      (tester) async {
    await pump(tester);
    marked.clear();
    // Leave the screen and open it again.
    await tester.pumpWidget(const SizedBox());
    await pump(tester);

    expect(marked, isEmpty);
    expect(find.text('New'), findsNothing);
  });

  testWidgets('no notes explains where they come from', (tester) async {
    notes = [];
    await pump(tester);

    expect(find.textContaining('No notes yet'), findsOneWidget);
    expect(find.textContaining('Care Team'), findsOneWidget);
  });

  testWidgets('a failed load can be tried again', (tester) async {
    status = 500;
    await pump(tester);
    expect(find.text('Try again'), findsOneWidget);

    status = 200;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Check before driving.'), findsOneWidget);
  });

  test('Recommendation.fromJson', () {
    final r = Recommendation.fromJson(note(70, 'Hi', read: true));
    expect(r.doctorName, 'Dr. Elif Kaya');
    expect(r.isRead, isTrue);
    expect(Recommendation.fromJson(note(71, 'Hi')).isRead, isFalse);
  });
}
