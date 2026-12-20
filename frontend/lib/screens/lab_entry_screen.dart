import 'package:flutter/material.dart';

import '../data/lab_store.dart';
import '../data/lab_text_parser.dart';
import '../services/api_exception.dart';
import '../services/lab_document_reader.dart';
import '../utils/client_uuid.dart';
import '../utils/form_helpers.dart';
import '../widgets/date_time_tile.dart';
import 'lab_results_screen.dart' show labAccent, labAccentLight;

/// One value the patient checks before it is saved.
class _Row {
  _Row({this.code, double? value, this.readFrom})
      : value = TextEditingController(
          text: value == null ? '' : formatNumber(value),
        );

  String? code;
  final TextEditingController value;

  /// The report line the value was read from, if it was read.
  final String? readFrom;

  /// Same id while retrying after an error, so a value is not saved twice.
  String clientUuid = newClientUuid();
}

/// Checks and saves lab values: the ones read from a report ([file] and
/// [parsed]) or typed by hand. On save the report file is uploaded first,
/// then each value is saved as a lab result.
class LabEntryScreen extends StatefulWidget {
  const LabEntryScreen({super.key, this.store, this.file, this.parsed});

  /// Defaults to [labStore].
  final LabStore? store;

  /// The report to keep; null when entering values by hand.
  final PickedLabFile? file;

  /// What was read from [file].
  final ParsedLabReport? parsed;

  @override
  State<LabEntryScreen> createState() => _LabEntryScreenState();
}

class _LabEntryScreenState extends State<LabEntryScreen> {
  LabStore get _store => widget.store ?? labStore;

  late DateTime takenAt;
  late final List<_Row> rows;

  /// The file was uploaded (on a retry after a failed value it is not sent
  /// again).
  bool fileSaved = false;
  bool isSaving = false;

  @override
  void initState() {
    super.initState();
    final takenOn = widget.parsed?.takenOn;
    takenAt = takenOn == null
        ? DateTime.now()
        : DateTime(takenOn.year, takenOn.month, takenOn.day, 9);
    rows = [
      for (final r in widget.parsed?.readings ?? const <LabReading>[])
        _Row(code: r.code, value: r.value, readFrom: r.line),
    ];
    if (rows.isEmpty) {
      rows.add(_Row());
    }
  }

  @override
  void dispose() {
    for (final row in rows) {
      row.value.dispose();
    }
    super.dispose();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// The rows to save, or null after showing what is wrong.
  List<({_Row row, double value})>? _checkedRows() {
    final checked = <({_Row row, double value})>[];
    for (final row in rows) {
      final text = row.value.text.trim();
      if (row.code == null && text.isEmpty) {
        continue; // an empty row is ignored
      }
      if (row.code == null) {
        _showMessage('Please choose the test for every value.');
        return null;
      }
      final value = parseUserNumber(text);
      final name = _store.typeOf(row.code!)?.name ?? row.code!;
      if (value == null ||
          value < 0 ||
          value > 999999.99 ||
          !hasAtMostDecimals(value, 2)) {
        _showMessage('Please enter a valid value for $name '
            '(at most 2 decimal places).');
        return null;
      }
      checked.add((row: row, value: value));
    }
    return checked;
  }

  Future<void> _save() async {
    if (isSaving) {
      return;
    }
    final checked = _checkedRows();
    if (checked == null) {
      return;
    }
    final file = widget.file;
    if (checked.isEmpty && (file == null || fileSaved)) {
      _showMessage('Please enter at least one value.');
      return;
    }
    if (takenAt.isAfter(DateTime.now())) {
      _showMessage('The date of the samples cannot be in the future.');
      return;
    }

    setState(() {
      isSaving = true;
    });

    var saved = 0;
    try {
      if (file != null && !fileSaved) {
        await _store.uploadDocument(
          bytes: file.bytes,
          fileName: file.fileName,
          takenAt: takenAt,
        );
        fileSaved = true;
      }
      for (final c in checked) {
        await _store.addResult(
          testType: c.row.code!,
          value: c.value,
          takenAt: takenAt,
          clientUuid: c.row.clientUuid,
          notes: file == null ? null : 'Read from lab report ${file.fileName}',
        );
        saved++;
        // Saved: not sent again if a later value fails.
        if (mounted) {
          setState(() {
            rows.remove(c.row);
          });
        }
      }
    } on ApiException catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        isSaving = false;
      });
      final field = e.fieldErrors.values.isEmpty ? null : e.fieldErrors.values.first;
      _showMessage(saved == 0 && !fileSaved
          ? (field ?? e.message)
          : 'Some values were saved, the rest were not: ${field ?? e.message}');
      return;
    }

    if (!mounted) {
      return;
    }
    _showMessage(saved == 0
        ? 'Lab report saved.'
        : saved == 1
            ? '1 lab result saved.'
            : '$saved lab results saved.');
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final file = widget.file;
    final readCount = widget.parsed?.readings.length ?? 0;

    return Scaffold(
      backgroundColor: const Color(0xFFF7FAFD),
      appBar: AppBar(
        title: const Text('Check Lab Results'),
        backgroundColor: const Color(0xFFF7FAFD),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        children: [
          if (file != null)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: labAccentLight,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  Icon(
                    file.isPdf ? Icons.picture_as_pdf_rounded : Icons.image_rounded,
                    color: labAccent,
                    size: 30,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          file.fileName,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          readCount == 0
                              ? 'No values could be read from the report. '
                                  'Enter them below; the report is saved too.'
                              : '$readCount values were read from the report. '
                                  'Please check each one against the report.',
                          key: const Key('labReadSummary'),
                          style: const TextStyle(fontSize: 12, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 20),
          const Text(
            'Date of the samples',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          DateTimeTile(
            value: takenAt,
            accentColor: labAccent,
            onChanged: (value) => setState(() => takenAt = value),
          ),
          const SizedBox(height: 20),
          const Text(
            'Values',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          for (final (index, row) in rows.indexed)
            _RowCard(
              key: ObjectKey(row),
              index: index,
              row: row,
              types: _store.types,
              onChanged: () => setState(() {}),
              onRemove: () => setState(() {
                rows.remove(row);
                row.value.dispose();
              }),
            ),
          TextButton.icon(
            onPressed: () => setState(() => rows.add(_Row())),
            icon: const Icon(Icons.add_rounded, color: labAccent),
            label: const Text('Add a test', style: TextStyle(color: labAccent)),
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 54,
            child: ElevatedButton.icon(
              onPressed: isSaving ? null : _save,
              icon: isSaving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                    )
                  : const Icon(Icons.check_rounded),
              label: Text(isSaving ? 'Saving...' : 'Save Lab Results'),
              style: ElevatedButton.styleFrom(
                backgroundColor: labAccent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RowCard extends StatelessWidget {
  const _RowCard({
    super.key,
    required this.index,
    required this.row,
    required this.types,
    required this.onChanged,
    required this.onRemove,
  });

  final int index;
  final _Row row;
  final List<LabTestType> types;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    LabTestType? type;
    for (final t in types) {
      if (t.code == row.code) {
        type = t;
      }
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: DropdownButtonFormField<String>(
                    key: Key('labTest$index'),
                    initialValue: type?.code,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Test', isDense: true),
                    items: [
                      for (final t in types)
                        DropdownMenuItem(value: t.code, child: Text(t.name, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (code) {
                      row.code = code;
                      row.clientUuid = newClientUuid();
                      onChanged();
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: TextField(
                    key: Key('labValue$index'),
                    controller: row.value,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => row.clientUuid = newClientUuid(),
                    decoration: InputDecoration(
                      labelText: 'Value',
                      isDense: true,
                      suffixText: type?.unit,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Remove',
                  onPressed: onRemove,
                  icon: const Icon(Icons.close_rounded, color: Color(0xFF9AA5B1)),
                ),
              ],
            ),
            if (row.readFrom != null)
              Padding(
                padding: const EdgeInsets.only(top: 6, right: 8),
                child: Text(
                  'Read from: ${row.readFrom}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: Color(0xFF718096)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
