import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// A temporary object URL and a clicked <a download> link.
Future<void> downloadFile(
  Uint8List bytes,
  String fileName,
  String mimeType,
) async {
  final blob = web.Blob(
    [bytes.toJS].toJS,
    web.BlobPropertyBag(type: mimeType),
  );
  final url = web.URL.createObjectURL(blob);
  final link = web.HTMLAnchorElement()
    ..href = url
    ..download = fileName
    ..style.display = 'none';
  web.document.body!.append(link);
  link.click();
  link.remove();
  // Freed a little later: revoking at once can cancel the download.
  Future.delayed(const Duration(minutes: 1), () => web.URL.revokeObjectURL(url));
}
