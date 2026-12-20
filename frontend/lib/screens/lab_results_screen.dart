import 'package:flutter/material.dart';

import '../data/lab_store.dart';
import '../data/lab_text_parser.dart';
import '../data/lab_trends.dart';
import '../services/api_exception.dart';
import '../services/lab_document_reader.dart';
import '../utils/form_helpers.dart';
import 'lab_document_viewer_screen.dart';
import 'lab_entry_screen.dart';
import 'lab_trend_screen.dart';

const labAccent = Color(0xFF1E9E8F);
const labAccentLight = Color(0xFFE4F6F3);

/// The patient's lab results of the last year, one card per test with its
/// latest value and how it changed (tap: LabTrendScreen), and their
/// uploaded lab reports. A report can be added from the camera, a photo or a PDF: the
/// phone reads the values from it, the patient checks them (LabEntryScreen),
/// and both the values and the original file are saved.
class LabResultsScreen extends StatefulWidget {
  const LabResultsScreen({
    super.key,
    this.store,
    this.pickFile,
    this.reader,
  });

  /// Defaults to [labStore].
  final LabStore? store;

  /// Defaults to [pickLabFile] (camera / gallery / file picker).
  final Future<PickedLabFile?> Function(LabFileSource source)? pickFile;

  /// Defaults to [DeviceLabDocumentReader] (text recognition on the phone).
  final LabDocumentReader? reader;

  @override
  State<LabResultsScreen> createState() => _LabResultsScreenState();
}

class _LabResultsScreenState extends State<LabResultsScreen> {
  LabStore get _store => widget.store ?? labStore;

  bool _loading = true;
  bool _reading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!_loading) {
      setState(() {
        _loading = true;
      });
    }
    String? error;
    try {
      await _store.load();
    } on ApiException catch (e) {
      error = e.message;
    }
    if (mounted) {
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _chooseSource() async {
    final choice = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'Add Lab Results',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded, color: labAccent),
              title: const Text('Take a photo of the report'),
              onTap: () => Navigator.pop(context, LabFileSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded, color: labAccent),
              title: const Text('Choose a photo'),
              onTap: () => Navigator.pop(context, LabFileSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.picture_as_pdf_rounded, color: labAccent),
              title: const Text('Choose a PDF'),
              onTap: () => Navigator.pop(context, LabFileSource.pdf),
            ),
            ListTile(
              leading: const Icon(Icons.edit_rounded, color: labAccent),
              title: const Text('Enter values by hand'),
              onTap: () => Navigator.pop(context, 'manual'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (!mounted || choice == null) {
      return;
    }
    if (choice == 'manual') {
      await _openEntry(null, null);
      return;
    }
    await _addFrom(choice as LabFileSource);
  }

  Future<void> _addFrom(LabFileSource source) async {
    final PickedLabFile? file;
    try {
      file = await (widget.pickFile ?? pickLabFile)(source);
    } catch (_) {
      _showMessage('The file could not be opened.');
      return;
    }
    if (!mounted || file == null) {
      return;
    }
    if (file.bytes.length > labFileMaxBytes) {
      _showMessage('The file must be at most 10 MB.');
      return;
    }

    setState(() {
      _reading = true;
    });
    ParsedLabReport parsed;
    try {
      final text = await (widget.reader ?? DeviceLabDocumentReader()).read(file);
      parsed = parseLabReport(text);
    } catch (_) {
      // The file is still kept; the values are entered by hand.
      parsed = const ParsedLabReport(readings: []);
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _reading = false;
    });
    await _openEntry(file, parsed);
  }

  Future<void> _openEntry(PickedLabFile? file, ParsedLabReport? parsed) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => LabEntryScreen(
          store: widget.store,
          file: file,
          parsed: parsed,
        ),
      ),
    );
  }

  Future<bool> _confirm(String title, String content) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    return confirmed == true && mounted;
  }

  Future<void> _deleteDocument(LabDocumentRecord d) async {
    if (!await _confirm('Delete this report?',
        '${d.fileName} will be removed. The values saved from it stay.')) {
      return;
    }
    try {
      await _store.deleteDocument(d.id);
    } on ApiException catch (e) {
      _showMessage(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7FAFD),
      appBar: AppBar(
        title: const Text('Lab Results'),
        backgroundColor: const Color(0xFFF7FAFD),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _reading ? null : _chooseSource,
        backgroundColor: labAccent,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.upload_file_rounded),
        label: const Text('Add lab results'),
      ),
      body: Stack(
        children: [
          ListenableBuilder(
            listenable: _store,
            builder: (context, _) => RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 100),
                children: [
                  const _Header(),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    _Notice(text: _error!),
                  ],
                  const SizedBox(height: 20),
                  const _SectionTitle('Results'),
                  if (_loading && _store.results.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_store.results.isEmpty)
                    const _Empty('No lab results in the last year.')
                  else
                    for (final trend in labTrends(_store.results, _store.types))
                      _TrendTile(
                        trend: trend,
                        onOpen: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => LabTrendScreen(
                              code: trend.code,
                              store: widget.store,
                            ),
                          ),
                        ),
                      ),
                  const SizedBox(height: 20),
                  const _SectionTitle('Lab Reports'),
                  if (!_loading && _store.documents.isEmpty)
                    const _Empty('No uploaded lab reports.')
                  else
                    for (final d in _store.documents)
                      _DocumentTile(
                        document: d,
                        onOpen: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => LabDocumentViewerScreen(
                              document: d,
                              store: widget.store,
                            ),
                          ),
                        ),
                        onDelete: () => _deleteDocument(d),
                      ),
                ],
              ),
            ),
          ),
          if (_reading)
            const ColoredBox(
              color: Color(0x88FFFFFF),
              child: Center(
                child: Card(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(color: labAccent),
                        SizedBox(height: 16),
                        Text('Reading the report...'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: labAccentLight,
        borderRadius: BorderRadius.circular(25),
      ),
      child: const Row(
        children: [
          Icon(Icons.biotech_rounded, size: 34, color: labAccent),
          SizedBox(width: 14),
          Expanded(
            child: Text(
              'Upload a photo or PDF of your lab report. The values are read on '
              'your phone; you check them before they are saved, and your care '
              'team can open the original report.',
              style: TextStyle(fontSize: 12, height: 1.45, color: Color(0xFF35635D)),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
      ),
    );
  }
}

/// One test: latest value and status, the change since the result before
/// and a small chart of the last year.
class _TrendTile extends StatelessWidget {
  const _TrendTile({required this.trend, required this.onOpen});

  final LabTrend trend;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final latest = trend.latest;
    final (label, color) = labStatusLabel(trend.status);
    final change = labChangeText(trend);
    final count = trend.results.length;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trend.name,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      change ??
                          (count == 1
                              ? formatLabDate(latest.takenAt)
                              : '$count results'),
                      style: const TextStyle(
                          fontSize: 11, color: Color(0xFF718096)),
                    ),
                  ],
                ),
              ),
              if (trend.chartPoints.length >= 2)
                SizedBox(
                  width: 64,
                  height: 30,
                  child: LabTrendChart(trend: trend, compact: true),
                ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${formatNumber(latest.value)} ${latest.unit}',
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                  if (label != null)
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                ],
              ),
              const Icon(Icons.chevron_right_rounded,
                  color: Color(0xFF9AA5B1)),
            ],
          ),
        ),
      ),
    );
  }
}

class _DocumentTile extends StatelessWidget {
  const _DocumentTile({
    required this.document,
    required this.onOpen,
    required this.onDelete,
  });

  final LabDocumentRecord document;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final kb = (document.sizeBytes / 1024).ceil();
    final size = kb >= 1024 ? '${(kb / 1024).toStringAsFixed(1)} MB' : '$kb KB';
    final date = document.takenAt ?? document.createdAt;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
          child: Row(
            children: [
              Icon(
                document.isPdf ? Icons.picture_as_pdf_rounded : Icons.image_rounded,
                color: labAccent,
                size: 30,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      document.fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${formatDateTime(date)} \u2022 $size',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF718096)),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Delete report',
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFF9AA5B1)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4E5),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(text, style: const TextStyle(fontSize: 12)),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Text(
        text,
        style: const TextStyle(fontSize: 13, color: Color(0xFF718096)),
      ),
    );
  }
}
