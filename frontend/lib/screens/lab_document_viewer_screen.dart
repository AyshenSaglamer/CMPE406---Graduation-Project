import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../data/lab_store.dart';
import '../services/api_exception.dart';

/// Shows an uploaded lab report: a PDF page by page, a photo with zoom.
/// The file is downloaded from the backend each time (it is not kept on the
/// phone).
class LabDocumentViewerScreen extends StatefulWidget {
  const LabDocumentViewerScreen({
    super.key,
    required this.document,
    this.store,
  });

  final LabDocumentRecord document;

  /// Defaults to [labStore].
  final LabStore? store;

  @override
  State<LabDocumentViewerScreen> createState() =>
      _LabDocumentViewerScreenState();
}

class _LabDocumentViewerScreenState extends State<LabDocumentViewerScreen> {
  Uint8List? _bytes;
  String? _error;

  @override
  void initState() {
    super.initState();
    _download();
  }

  Future<void> _download() async {
    try {
      final bytes =
          await (widget.store ?? labStore).downloadDocument(widget.document.id);
      if (mounted) {
        setState(() => _bytes = bytes);
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _error = e.message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    final Widget body;
    if (_error != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center),
        ),
      );
    } else if (bytes == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (widget.document.isPdf) {
      body = PdfViewer.data(bytes, sourceName: 'lab-document-${widget.document.id}');
    } else {
      body = InteractiveViewer(
        maxScale: 6,
        child: Center(child: Image.memory(bytes, key: const Key('labDocumentImage'))),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(widget.document.fileName)),
      body: body,
    );
  }
}
