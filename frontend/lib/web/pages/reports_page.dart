import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../data/care_patients_store.dart';
import '../../data/health_report.dart';
import '../../services/api_exception.dart';
import '../../services/report_pdf.dart';
import '../../theme/app_theme.dart';
import '../download_file.dart';
import '../widgets/panel_card.dart';

/// Saves a file in the browser; tests pass their own.
typedef ReportDownloader = Future<void> Function(
  Uint8List bytes,
  String fileName,
  String mimeType,
);

/// Reads one patient's report for a period; tests pass their own.
typedef ReportLoader = Future<HealthReport> Function(
  CarePatient patient,
  DateTime from,
  DateTime to,
);

/// The doctor panel's Reports section: choose a patient and a period, see the
/// summary, download it as a PDF (to print or file) or a CSV (for a
/// spreadsheet). The same report as the mobile app's; only the kinds of logs
/// the patient shares are read.
class ReportsPage extends StatefulWidget {
  const ReportsPage({
    super.key,
    this.patientsStore,
    this.loadReport,
    this.download,
    this.today,
  });

  /// Defaults to the app's [carePatientsStore].
  final CarePatientsStore? patientsStore;

  /// Defaults to [HealthReport.load] with the patient's share flags.
  final ReportLoader? loadReport;

  /// Defaults to [downloadFile].
  final ReportDownloader? download;

  /// The period's last day; defaults to today.
  final DateTime? today;

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  static const periods = [7, 14, 30, 90];

  List<CarePatient> patients = const [];
  CarePatient? patient;
  int days = 14;

  bool loadingPatients = true;
  String? patientsError;

  HealthReport? report;
  bool loadingReport = false;
  String? reportError;

  /// 'pdf' or 'csv' while that file is being made.
  String? exporting;

  int _request = 0;

  @override
  void initState() {
    super.initState();
    loadPatients();
  }

  Future<void> loadPatients() async {
    setState(() {
      loadingPatients = true;
      patientsError = null;
    });
    try {
      final result =
          await (widget.patientsStore ?? carePatientsStore).load();
      result.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      if (!mounted) return;
      setState(() => patients = result);
      if (result.isNotEmpty) select(result.first);
    } on ApiException catch (e) {
      if (mounted) setState(() => patientsError = e.message);
    } finally {
      if (mounted) setState(() => loadingPatients = false);
    }
  }

  void select(CarePatient p) {
    setState(() => patient = p);
    loadReport();
  }

  DateTime get to {
    final t = widget.today ?? DateTime.now();
    return DateTime(t.year, t.month, t.day);
  }

  DateTime get from => to.subtract(Duration(days: days - 1));

  Future<void> loadReport() async {
    final p = patient;
    if (p == null) return;
    final request = ++_request;
    setState(() {
      loadingReport = true;
      reportError = null;
    });
    try {
      final loader = widget.loadReport ??
          (CarePatient p, DateTime from, DateTime to) => HealthReport.load(
                from: from,
                to: to,
                patientName: p.name,
                patientId: p.id,
                glucoseShared: p.canViewGlucose,
                insulinShared: p.canViewMedications,
                mealsShared: p.canViewMeals,
                activityShared: p.canViewActivity,
              );
      final result = await loader(p, from, to);
      if (!mounted || request != _request) return;
      setState(() => report = result);
    } on ApiException catch (e) {
      if (!mounted || request != _request) return;
      setState(() {
        report = null;
        reportError = e.message;
      });
    } finally {
      if (mounted && request == _request) {
        setState(() => loadingReport = false);
      }
    }
  }

  Future<void> export(String kind) async {
    final r = report;
    if (r == null) return;
    setState(() => exporting = kind);
    try {
      final Uint8List bytes;
      final String fileName;
      final String mimeType;
      if (kind == 'pdf') {
        bytes = await buildReportPdf(r);
        fileName = '${_slug(r.patientName)}-${r.fileBaseName}.pdf';
        mimeType = 'application/pdf';
      } else {
        bytes = Uint8List.fromList(utf8.encode(r.toCsv()));
        fileName = '${_slug(r.patientName)}-${r.fileBaseName}.csv';
        mimeType = 'text/csv';
      }
      await (widget.download ?? downloadFile)(bytes, fileName, mimeType);
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text('Downloaded $fileName')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('The file could not be made. Try again.')),
      );
    } finally {
      if (mounted) setState(() => exporting = null);
    }
  }

  /// "Ayşe Kaya" -> "ayse-kaya": a file name without spaces or accents.
  static String _slug(String name) {
    const map = {
      'ç': 'c', 'ğ': 'g', 'ı': 'i', 'ö': 'o', 'ş': 's', 'ü': 'u',
      'Ç': 'c', 'Ğ': 'g', 'İ': 'i', 'Ö': 'o', 'Ş': 's', 'Ü': 'u',
    };
    final ascii = name.split('').map((c) => map[c] ?? c).join().toLowerCase();
    final slug = ascii
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return slug.isEmpty ? 'patient' : slug;
  }

  @override
  Widget build(BuildContext context) {
    if (loadingPatients) {
      return const Padding(
        padding: EdgeInsets.all(40),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (patientsError != null) {
      return PanelCard(
        child: Row(
          children: [
            Expanded(child: MutedText(patientsError!)),
            TextButton(onPressed: loadPatients, child: const Text('Try again')),
          ],
        ),
      );
    }
    if (patients.isEmpty) {
      return const PanelCard(
        child: MutedText(
          'No patients share their data with you yet. A patient adds you '
          'from the DiaMate app with your email address.',
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 16,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 280,
              child: DropdownButtonFormField<int>(
                initialValue: patient?.id,
                decoration: const InputDecoration(
                  labelText: 'Patient',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final p in patients)
                    DropdownMenuItem(value: p.id, child: Text(p.name)),
                ],
                onChanged: (id) =>
                    select(patients.firstWhere((p) => p.id == id)),
              ),
            ),
            SegmentedButton<int>(
              showSelectedIcon: false,
              segments: [
                for (final p in periods)
                  ButtonSegment(value: p, label: Text('$p days')),
              ],
              selected: {days},
              onSelectionChanged: (selection) {
                setState(() => days = selection.first);
                loadReport();
              },
            ),
          ],
        ),
        const SizedBox(height: 20),
        _reportCard(),
      ],
    );
  }

  Widget _reportCard() {
    final r = report;
    final ready = r != null && !r.isEmpty && exporting == null && !loadingReport;

    Widget button(String kind, String label, IconData icon) {
      final busy = exporting == kind;
      final onPressed = ready ? () => export(kind) : null;
      final iconWidget = busy
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(icon, size: 18);
      return kind == 'pdf'
          ? FilledButton.icon(
              onPressed: onPressed, icon: iconWidget, label: Text(label))
          : OutlinedButton.icon(
              onPressed: onPressed, icon: iconWidget, label: Text(label));
    }

    return PanelCard(
      title: '${patient?.name ?? ''} · '
          '${formatReportDay(from)} – ${formatReportDay(to)}',
      trailing: Wrap(
        spacing: 8,
        children: [
          button('pdf', 'Download PDF', Icons.picture_as_pdf_rounded),
          button('csv', 'Download CSV', Icons.table_chart_rounded),
        ],
      ),
      child: _summary(),
    );
  }

  Widget _summary() {
    if (loadingReport && report == null) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (reportError != null) {
      return Row(
        children: [
          Expanded(child: MutedText(reportError!)),
          TextButton(onPressed: loadReport, child: const Text('Try again')),
        ],
      );
    }
    final r = report;
    if (r == null) return const SizedBox.shrink();

    String n(double? v, String unit) =>
        v == null ? '–' : '${formatReportNumber(v)} $unit';
    String pct(double v) => '${v.round()} %';
    // A kind that is not shared was not read: "0 doses" would be wrong.
    String shared(String kind, String value) =>
        r.notShared.contains(kind) ? 'Not shared' : value;

    final tiles = <(String, String)>[
      ('Glucose readings', '${r.glucose.length}'),
      ('Average glucose', n(r.averageGlucose, 'mg/dL')),
      ('Lowest / highest',
          r.glucose.isEmpty
              ? '–'
              : '${formatReportNumber(r.lowestGlucose!)} / '
                  '${formatReportNumber(r.highestGlucose!)}'),
      ('In range (70–180)', r.glucose.isEmpty ? '–' : pct(r.inRangePercent)),
      ('Below / above',
          r.glucose.isEmpty
              ? '–'
              : '${pct(r.belowRangePercent)} / ${pct(r.aboveRangePercent)}'),
      ('Insulin',
          shared('Insulin',
              '${r.insulin.length} doses · ${n(r.insulinTotal, 'units')}')),
      ('Meals',
          shared('Meals', '${r.meals.length} · ${n(r.carbsTotal, 'g carbs')}')),
      ('Activity',
          shared('Activity',
              '${r.activities.length} · ${n(r.activityMinutes, 'min')}')),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (r.notShared.isNotEmpty) ...[
          MutedText('Not shared with you: ${r.notShared.join(', ')}. '
              'The report leaves them out.'),
          const SizedBox(height: 12),
        ],
        if (r.isEmpty)
          const MutedText('Nothing was logged in this period, so there is no '
              'report to download. Try a longer period.')
        else
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final (label, value) in tiles)
                Container(
                  width: 200,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF7FAFD),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label,
                          style: const TextStyle(
                              fontSize: 12,
                              color: DiaMateTheme.textSecondary)),
                      const SizedBox(height: 4),
                      Text(value,
                          style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: DiaMateTheme.textPrimary)),
                    ],
                  ),
                ),
            ],
          ),
        const SizedBox(height: 12),
        const MutedText('The PDF has the summary and every log as a table; '
            'the CSV has one row per log for a spreadsheet.'),
      ],
    );
  }
}
