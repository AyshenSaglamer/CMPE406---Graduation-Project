import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../data/lab_store.dart';
import '../services/api_exception.dart';

/// Shows an uploaded lab report: the pages of a PDF one under the other, a
/// photo as it is; both can be zoomed. The file is downloaded from the
/// backend each time (it is not kept on the phone).
class LabDocumentViewerScreen extends StatefulWidget {
  const LabDocumentViewerScreen({
    super.key,
    required this.document,
    this.store,
  });

  final LabDocumentRecord document;

  /// Defaults to [labStore].
  final LabStore? store;

  /// PDF pages shown at most.
  static const int maxPages = 20;

  @override
  State<LabDocumentViewerScreen> createState() =>
      _LabDocumentViewerScreenState();
}

class _LabDocumentViewerScreenState extends State<LabDocumentViewerScreen> {
  /// The photo, or the pictures of the PDF's pages.
  List<Uint8List>? _pages;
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
      final pages = <Uint8List>[];
      if (widget.document.isPdf) {
        await for (final page in Printing.raster(bytes, dpi: 150)) {
          pages.add(await page.toPng());
          if (pages.length == LabDocumentViewerScreen.maxPages) {
            break;
          }
        }
      } else {
        pages.add(bytes);
      }
      if (mounted) {
        setState(() => _pages = pages);
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _error = e.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'The report could not be shown.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = _pages;
    final Widget body;
    if (_error != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center),
        ),
      );
    } else if (pages == null) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = InteractiveViewer(
        maxScale: 6,
        constrained: false,
        child: SizedBox(
          width: MediaQuery.sizeOf(context).width,
          child: Column(
            children: [
              for (final (index, page) in pages.indexed)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Image.memory(page, key: Key('labDocumentPage$index')),
                ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(widget.document.fileName)),
      body: body,
    );
  }
}
