// Measures lab OCR accuracy on a real device: every report of the corpus
// (tool/lab_ocr/make_corpus.py) is read by the phone's text recognition
// (DeviceLabDocumentReader, the code the app uses) and the recognised lines are
// sent back to tool/lab_ocr/corpus_server.py, which saves them as a fixture
// (each line's text and corners, as JSON).
// The parser is scored on those fixtures by test/lab_ocr_corpus_test.dart.
//
//   python tool/lab_ocr/corpus_server.py <corpus_dir> test/fixtures/lab_ocr
//   flutter test integration_test/lab_ocr_accuracy_test.dart -d emulator-5554
//
// The emulator reaches the computer's 127.0.0.1 as 10.0.2.2.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gradia/services/lab_document_reader.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';

const _server = String.fromEnvironment(
  'LAB_CORPUS_URL',
  defaultValue: 'http://10.0.2.2:8099',
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('read every corpus report with on-device OCR', (tester) async {
    await tester.runAsync(() async {
      final truth = jsonDecode(
        utf8.decode((await http.get(Uri.parse('$_server/truth.json'))).bodyBytes),
      ) as Map<String, dynamic>;
      final reader = DeviceLabDocumentReader();

      for (final name in truth.keys) {
        final file = await http.get(Uri.parse('$_server/${Uri.encodeComponent(name)}'));
        expect(file.statusCode, 200, reason: name);
        final watch = Stopwatch()..start();
        final pages = await reader.readLines(
          PickedLabFile(bytes: file.bodyBytes, fileName: name),
        );
        watch.stop();
        final json = [
          for (final page in pages)
            [
              for (final line in page)
                {
                  't': line.text,
                  'b': [line.box.left, line.box.top, line.box.width, line.box.height],
                  if (line.corners != null)
                    'c': [for (final p in line.corners!) [p.dx, p.dy]],
                },
            ],
        ];
        await http.post(
          Uri.parse('$_server/result/${Uri.encodeComponent(name)}'),
          headers: {'X-Elapsed-Ms': '${watch.elapsedMilliseconds}'},
          body: utf8.encode(jsonEncode(json)),
        );
        // ignore: avoid_print
        print('OCR $name: ${pages.fold<int>(0, (n, p) => n + p.length)} lines, '
            '${watch.elapsedMilliseconds} ms');
      }
    });
  }, timeout: const Timeout(Duration(minutes: 15)));

  testWidgets('broken and empty files end without values, never hang',
      (tester) async {
    await tester.runAsync(() async {
      final reader = DeviceLabDocumentReader();
      // A blank page: a white PNG (from the corpus server).
      final blank = await http.get(Uri.parse('$_server/extra_blank.png'));
      final cases = {
        'broken.pdf': utf8.encode('%PDF-1.4 this is not really a pdf'),
        'empty.pdf': <int>[],
        'broken.jpg': [0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3],
        'blank.png': blank.bodyBytes,
      };
      for (final MapEntry(key: name, value: bytes) in cases.entries) {
        String? text;
        Object? error;
        try {
          text = await reader
              .read(PickedLabFile(bytes: Uint8List.fromList(bytes), fileName: name))
              .timeout(const Duration(seconds: 60));
        } on TimeoutException {
          fail('$name: reading did not end');
        } catch (e) {
          error = e;
        }
        // The app treats an error like a report with no values.
        // ignore: avoid_print
        print('EDGE $name: ${error == null ? 'text "${text!.trim()}"' : 'error ${error.runtimeType}'}');
        if (error == null) {
          expect(text!.trim(), isEmpty, reason: name);
        }
      }
    });
  });
}
