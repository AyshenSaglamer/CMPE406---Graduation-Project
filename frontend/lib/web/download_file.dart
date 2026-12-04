import 'dart:typed_data';

import 'download_file_stub.dart'
    if (dart.library.js_interop) 'download_file_web.dart' as impl;

/// Saves [bytes] as [fileName] through the browser's download (web panel).
/// Outside a browser (tests, mobile) it is not supported and throws.
Future<void> downloadFile(Uint8List bytes, String fileName, String mimeType) =>
    impl.downloadFile(bytes, fileName, mimeType);
