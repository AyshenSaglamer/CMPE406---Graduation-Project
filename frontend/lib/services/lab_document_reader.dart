import 'dart:io';
import 'dart:typed_data';
import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'package:file_picker/file_picker.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:printing/printing.dart';

/// A lab report file the patient chose: its bytes and name.
class PickedLabFile {
  const PickedLabFile({required this.bytes, required this.fileName});

  final Uint8List bytes;
  final String fileName;

  bool get isPdf => fileName.toLowerCase().endsWith('.pdf');
}

/// Where a lab report comes from.
enum LabFileSource { camera, gallery, pdf }

/// The backend keeps files of at most 10 MB.
const int labFileMaxBytes = 10 * 1024 * 1024;

/// Opens the camera, the gallery or the file picker; null when cancelled.
/// Photos are scaled down (text stays readable at 2400 px) to stay far under
/// the 10 MB limit.
Future<PickedLabFile?> pickLabFile(LabFileSource source) async {
  if (source == LabFileSource.pdf) {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    if (file == null) {
      return null;
    }
    return PickedLabFile(bytes: await file.readAsBytes(), fileName: file.name);
  }

  final photo = await ImagePicker().pickImage(
    source: source == LabFileSource.camera
        ? ImageSource.camera
        : ImageSource.gallery,
    maxWidth: 2400,
    maxHeight: 2400,
    imageQuality: 90,
  );
  if (photo == null) {
    return null;
  }
  final name = photo.name.toLowerCase().endsWith('.png')
      ? 'lab-report.png'
      : 'lab-report.jpg';
  return PickedLabFile(bytes: await photo.readAsBytes(), fileName: name);
}

/// Turns a lab report file into text, on the phone (nothing is sent to a
/// text service). Tests pass a fake.
abstract class LabDocumentReader {
  Future<String> read(PickedLabFile file);
}

/// Photos: Google ML Kit text recognition (Latin script, on device).
/// PDFs: the first pages are drawn as pictures (printing) and read like
/// photos, so a scanned PDF without text works too.
class DeviceLabDocumentReader implements LabDocumentReader {
  /// Pages read from a PDF; lab reports are short.
  static const int maxPdfPages = 5;

  @override
  Future<String> read(PickedLabFile file) async {
    final pages = await readLines(file);
    return pages.map(linesInRows).join('\n');
  }

  /// The recognised lines of every page, with where they are on the page.
  Future<List<List<OcrLine>>> readLines(PickedLabFile file) async {
    if (!file.isPdf) {
      return [await _readPhoto(file.bytes, file.fileName)];
    }
    final pages = <List<OcrLine>>[];
    await for (final page in Printing.raster(file.bytes, dpi: 200)) {
      pages.add(await _readPhoto(await page.toPng(), 'page.png'));
      if (pages.length == maxPdfPages) {
        break;
      }
    }
    return pages;
  }

  Future<List<OcrLine>> _readPhoto(Uint8List bytes, String name) async {
    final dir = await Directory.systemTemp.createTemp('lab');
    final path = '${dir.path}/$name';
    try {
      await File(path).writeAsBytes(bytes, flush: true);
      return await _recognise(path);
    } finally {
      await dir.delete(recursive: true);
    }
  }

  Future<List<OcrLine>> _recognise(String path) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final result = await recognizer.processImage(InputImage.fromFilePath(path));
      return [
        for (final block in result.blocks)
          for (final line in block.lines)
            OcrLine(
              line.text,
              line.boundingBox,
              corners: line.cornerPoints.length == 4
                  ? [
                      for (final p in line.cornerPoints)
                        Offset(p.x.toDouble(), p.y.toDouble()),
                    ]
                  : null,
            ),
      ];
    } finally {
      await recognizer.close();
    }
  }
}

/// A line of text the phone recognised.
class OcrLine {
  const OcrLine(this.text, this.box, {this.corners});

  final String text;

  /// Upright rectangle around the line.
  final Rect box;

  /// The line's own corners (top-left, top-right, bottom-right, bottom-left):
  /// on a tilted photo they show the tilt, which [box] hides.
  final List<Offset>? corners;

  Offset get _centre => corners == null
      ? box.center
      : Offset(
          corners!.map((p) => p.dx).reduce((a, b) => a + b) / 4,
          corners!.map((p) => p.dy).reduce((a, b) => a + b) / 4,
        );

  /// Height of the text itself (on a tilted line, less than [box]'s).
  double get _height => corners == null
      ? box.height
      : ((corners![3] - corners![0]).distance + (corners![2] - corners![1]).distance) / 2;
}

/// Text recognition returns the columns of a table as separate blocks (all
/// test names, then all values). Lines whose vertical centres are close are
/// put back into one row, left to right, so "LDL Kolesterol" and its "135"
/// end up on the same line again.
///
/// A photo is rarely straight: on a page tilted by 2 degrees the value at the
/// right of a row sits a whole line higher than its name at the left. The
/// page's tilt is found first (the angle at which the most lines line up in
/// rows, from -8 to 8 degrees) and turned back, so rows are found as they are
/// printed.
String linesInRows(List<OcrLine> lines) {
  if (lines.isEmpty) {
    return '';
  }
  final tilt = _pageTilt(lines);
  final sin = math.sin(tilt), cos = math.cos(tilt);

  final placed = [
    for (final line in lines)
      (
        line: line,
        x: line._centre.dx * cos + line._centre.dy * sin,
        y: -line._centre.dx * sin + line._centre.dy * cos,
        height: line._height,
      ),
  ]..sort((a, b) => a.y.compareTo(b.y));

  final rows = <List<({OcrLine line, double x, double y, double height})>>[];
  for (final item in placed) {
    final row = rows.isEmpty ? null : rows.last;
    if (row != null) {
      final first = row.first;
      final tolerance = math.min(first.height, item.height) / 2;
      if ((item.y - first.y).abs() <= tolerance) {
        row.add(item);
        continue;
      }
    }
    rows.add([item]);
  }
  return rows
      .map((row) => (row..sort((a, b) => a.x.compareTo(b.x)))
          .map((item) => item.line.text)
          .join('   '))
      .join('\n');
}

/// The page's tilt in radians: the angle, in steps of 0.1 degree, at which
/// the centres of the lines fall best into rows (the sum, over pairs of
/// lines, of how close their heights are within half a line). Straight wins
/// a tie.
double _pageTilt(List<OcrLine> lines) {
  if (lines.length < 3) {
    return 0;
  }
  final centres = [for (final l in lines) l._centre];
  final heights = [for (final l in lines) l._height]..sort();
  final band = heights[heights.length ~/ 2] / 2;
  if (band <= 0) {
    return 0;
  }

  double score(double angle) {
    final sin = math.sin(angle), cos = math.cos(angle);
    final ys = [for (final c in centres) -c.dx * sin + c.dy * cos]..sort();
    var total = 0.0;
    for (var i = 0; i < ys.length; i++) {
      for (var j = i + 1; j < ys.length && ys[j] - ys[i] < band; j++) {
        total += 1 - (ys[j] - ys[i]) / band;
      }
    }
    return total;
  }

  var best = 0.0;
  var bestScore = score(0);
  for (var step = 1; step <= 80; step++) {
    for (final sign in const [1, -1]) {
      final angle = sign * step * math.pi / 1800;
      final s = score(angle);
      if (s > bestScore + 1e-9) {
        best = angle;
        bestScore = s;
      }
    }
  }
  return best;
}
