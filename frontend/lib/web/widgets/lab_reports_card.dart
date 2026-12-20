import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../data/lab_store.dart';
import '../../services/api_exception.dart';
import '../../theme/app_theme.dart';
import '../../utils/form_helpers.dart';
import '../download_file.dart';
import 'panel_card.dart';

/// Saves a file in the browser; tests pass a fake.
typedef FileDownloader = Future<void> Function(
    Uint8List bytes, String fileName, String mimeType);

/// A patient's lab results (last year, newest first, with the catalogue's
/// target status) and the lab reports they uploaded, which the doctor can
/// download. Shared with the "reports" permission, like the backend's
/// lab-results and lab-documents endpoints; the doctor cannot delete the
/// patient's uploads.
class LabReportsCard extends StatefulWidget {
  const LabReportsCard({
    super.key,
    required this.patientId,
    required this.shared,
    this.store,
    this.download = downloadFile,
  });

  final int patientId;

  /// The patient shares "reports" with this doctor.
  final bool shared;

  /// Defaults to a [LabStore] for [patientId]; tests pass their own.
  final LabStore? store;

  final FileDownloader download;

  /// Results shown before "Show all".
  static const int collapsedRows = 8;

  @override
  State<LabReportsCard> createState() => _LabReportsCardState();
}

class _LabReportsCardState extends State<LabReportsCard> {
  late final LabStore store =
      widget.store ?? LabStore(patientId: widget.patientId);

  bool loading = true;
  bool showAll = false;
  String? error;
  final downloading = <int>{};

  @override
  void initState() {
    super.initState();
    if (widget.shared) {
      load();
    }
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      await store.load();
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> download(LabDocumentRecord d) async {
    setState(() => downloading.add(d.id));
    try {
      final bytes = await store.downloadDocument(d.id);
      await widget.download(bytes, d.fileName, d.contentType);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => downloading.remove(d.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    const title = 'Lab results and reports';
    if (!widget.shared) {
      return const PanelCard(
        title: title,
        child: MutedText('This patient does not share their reports and lab '
            'results with you.'),
      );
    }
    if (loading) {
      return const PanelCard(
        title: title,
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    if (error != null) {
      return PanelCard(
        title: title,
        child: Row(
          children: [
            Expanded(child: MutedText(error!)),
            TextButton(onPressed: load, child: const Text('Try again')),
          ],
        ),
      );
    }

    final results = store.results;
    final visible = showAll
        ? results
        : results.take(LabReportsCard.collapsedRows).toList();

    return PanelCard(
      title: title,
      trailing: IconButton(
        tooltip: 'Refresh lab results',
        onPressed: load,
        icon: const Icon(Icons.refresh_rounded, size: 20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Subtitle('Results, last 12 months'),
          if (results.isEmpty)
            const MutedText('No lab results in the last 12 months.')
          else ...[
            for (final r in visible)
              _ResultRow(record: r, type: store.typeOf(r.testType)),
            if (results.length > LabReportsCard.collapsedRows)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() => showAll = !showAll),
                  child: Text(showAll
                      ? 'Show fewer'
                      : 'Show all ${results.length} results'),
                ),
              ),
          ],
          const SizedBox(height: 20),
          const _Subtitle('Uploaded lab reports'),
          if (store.documents.isEmpty)
            const MutedText('No uploaded lab reports.')
          else
            for (final d in store.documents)
              _DocumentRow(
                document: d,
                busy: downloading.contains(d.id),
                onDownload: () => download(d),
              ),
        ],
      ),
    );
  }
}

class _Subtitle extends StatelessWidget {
  const _Subtitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: DiaMateTheme.textSecondary,
        ),
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.record, required this.type});

  final LabResultRecord record;
  final LabTestType? type;

  @override
  Widget build(BuildContext context) {
    final (String? label, Color color) = switch (labTargetStatus(record, type)) {
      LabTargetStatus.inRange => ('In range', DiaMateTheme.success),
      LabTargetStatus.high => ('High', DiaMateTheme.danger),
      LabTargetStatus.low => ('Low', DiaMateTheme.warning),
      LabTargetStatus.unknown => (null, DiaMateTheme.textSecondary),
    };

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFEEF2F7))),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              type?.name ?? record.testType,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              '${formatNumber(record.value)} ${record.unit}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          SizedBox(
            width: 72,
            child: label == null
                ? const SizedBox.shrink()
                : Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
          ),
          Text(
            formatDateTime(record.takenAt),
            style: const TextStyle(fontSize: 12, color: DiaMateTheme.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _DocumentRow extends StatelessWidget {
  const _DocumentRow({
    required this.document,
    required this.busy,
    required this.onDownload,
  });

  final LabDocumentRecord document;
  final bool busy;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    final kb = (document.sizeBytes / 1024).ceil();
    final size = kb >= 1024 ? '${(kb / 1024).toStringAsFixed(1)} MB' : '$kb KB';
    final date = document.takenAt ?? document.createdAt;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(
            document.isPdf ? Icons.picture_as_pdf_rounded : Icons.image_rounded,
            color: DiaMateTheme.primary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  document.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  '${formatDateTime(date)} \u2022 $size',
                  style: const TextStyle(
                      fontSize: 12, color: DiaMateTheme.textSecondary),
                ),
              ],
            ),
          ),
          TextButton.icon(
            onPressed: busy ? null : onDownload,
            icon: busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.download_rounded, size: 18),
            label: Text('Download', semanticsLabel: 'Download ${document.fileName}'),
          ),
        ],
      ),
    );
  }
}
