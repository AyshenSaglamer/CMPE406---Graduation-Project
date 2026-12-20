import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:file_picker/file_picker.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:pdfrx/pdfrx.dart';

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
/// PDFs: the PDF's own text (pdfium); a scanned PDF without text has its
/// first pages drawn as pictures and read like photos.
class DeviceLabDocumentReader implements LabDocumentReader {
  /// Pages read from a PDF; lab reports are short.
  static const int maxPdfPages = 5;

  static bool _pdfrxReady = false;

  @override
  Future<String> read(PickedLabFile file) async {
    return file.isPdf ? _readPdf(file.bytes) : _readPhoto(file.bytes, file.fileName);
  }

  Future<String> _readPhoto(Uint8List bytes, String name) async {
    final dir = await Directory.systemTemp.createTemp('lab');
    final path = '${dir.path}/$name';
    try {
      await File(path).writeAsBytes(bytes, flush: true);
      return await _recognise(path);
    } finally {
      await dir.delete(recursive: true);
    }
  }

  Future<String> _recognise(String path) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final result = await recognizer.processImage(InputImage.fromFilePath(path));
      return linesInRows([
        for (final block in result.blocks)
          for (final line in block.lines) (text: line.text, box: line.boundingBox),
      ]);
    } finally {
      await recognizer.close();
    }
  }

  Future<String> _readPdf(Uint8List bytes) async {
    if (!_pdfrxReady) {
      await pdfrxFlutterInitialize();
      _pdfrxReady = true;
    }
    final document = await PdfDocument.openData(bytes, sourceName: 'lab-report');
    try {
      final pages = document.pages.take(maxPdfPages).toList();
      final text = StringBuffer();
      for (final page in pages) {
        final pageText = await page.loadStructuredText();
        text.writeln(pageText.fullText);
      }
      if (text.toString().trim().length >= 20) {
        return text.toString();
      }

      // A scanned PDF: read the pictures of its pages.
      final scanned = StringBuffer();
      for (final page in pages) {
        final scale = 2400 / (page.width > page.height ? page.width : page.height);
        final image = await page.render(
          fullWidth: page.width * scale,
          fullHeight: page.height * scale,
          backgroundColor: 0xFFFFFFFF,
        );
        if (image == null) {
          continue;
        }
        try {
          final picture = img.Image.fromBytes(
            width: image.width,
            height: image.height,
            bytes: image.pixels.buffer,
            numChannels: 4,
            order: img.ChannelOrder.bgra,
          );
          scanned.writeln(await _readPhoto(img.encodePng(picture), 'page.png'));
        } finally {
          image.dispose();
        }
      }
      return scanned.toString();
    } finally {
      await document.dispose();
    }
  }
}

/// Text recognition returns the columns of a table as separate blocks (all
/// test names, then all values). Lines whose vertical centres are close are
/// put back into one row, left to right, so "LDL Kolesterol" and its "135"
/// end up on the same line again.
String linesInRows(List<({String text, Rect box})> lines) {
  if (lines.isEmpty) {
    return '';
  }
  final sorted = [...lines]..sort((a, b) => a.box.center.dy.compareTo(b.box.center.dy));
  final rows = <List<({String text, Rect box})>>[];
  for (final line in sorted) {
    final row = rows.isEmpty ? null : rows.last;
    if (row != null) {
      final first = row.first.box;
      final tolerance = (first.height < line.box.height ? first.height : line.box.height) / 2;
      if ((line.box.center.dy - first.center.dy).abs() <= tolerance) {
        row.add(line);
        continue;
      }
    }
    rows.add([line]);
  }
  return rows
      .map((row) => (row..sort((a, b) => a.box.left.compareTo(b.box.left)))
          .map((l) => l.text)
          .join('   '))
      .join('\n');
}
