import 'package:flutter/material.dart';

import '../../data/patient_summary_store.dart';
import '../../services/api_exception.dart';
import '../../theme/app_theme.dart';

/// Colours of the glucose bands, shared by the panel's pages.
class GlucoseColors {
  static const below = DiaMateTheme.danger;
  static const inRange = DiaMateTheme.success;
  static const above = DiaMateTheme.warning;
  static const none = Color(0xFFE4ECF5);

  /// Colour of one reading against the patient's own target range.
  static Color of(int mgdl, int targetMin, int targetMax) {
    if (mgdl < targetMin) return below;
    if (mgdl > targetMax) return above;
    return inRange;
  }
}

/// "just now", "25 min ago", "3 h ago", "2 days ago", or the date.
String timeAgo(DateTime time, {DateTime? now}) {
  final diff = (now ?? DateTime.now()).difference(time);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  if (diff.inDays < 7) return diff.inDays == 1 ? '1 day ago' : '${diff.inDays} days ago';
  final d = time;
  return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
}

/// The doctor's patients: who needs attention, latest glucose, time in range
/// over a chosen period and open alerts (GET /care-team/patients/summary).
class PatientsPage extends StatefulWidget {
  const PatientsPage({super.key, this.store, this.onOpen});

  /// Defaults to the app's [patientSummaryStore]; tests pass their own.
  final PatientSummaryStore? store;

  /// Opens a patient's details; rows are not clickable without it.
  final ValueChanged<PatientSummary>? onOpen;

  @override
  State<PatientsPage> createState() => _PatientsPageState();
}

class _PatientsPageState extends State<PatientsPage> {
  static const periods = [7, 14, 30, 90];

  int days = 14;
  String query = '';
  bool loading = true;
  String? error;
  List<PatientSummary> patients = const [];

  PatientSummaryStore get store => widget.store ?? patientSummaryStore;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await store.load(days: days);
      if (!mounted) return;
      setState(() => patients = result);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  List<PatientSummary> get visible {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return patients;
    return patients.where((p) => p.name.toLowerCase().contains(q)).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _toolbar(),
        const SizedBox(height: 20),
        if (loading && patients.isEmpty)
          const Padding(
            padding: EdgeInsets.all(48),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (error != null)
          _Message(
            icon: Icons.cloud_off_rounded,
            title: 'Could not load your patients',
            text: error!,
            action: TextButton(onPressed: load, child: const Text('Try again')),
          )
        else if (patients.isEmpty)
          const _Message(
            icon: Icons.people_outline_rounded,
            title: 'No patients yet',
            text: 'Patients add you to their care team in the DiaMate app '
                'with your email address. Once you accept, they appear here.',
          )
        else ...[
          _StatCards(patients: patients, days: days),
          const SizedBox(height: 20),
          _PatientTable(
            patients: visible,
            days: days,
            onOpen: widget.onOpen,
          ),
        ],
      ],
    );
  }

  Widget _toolbar() {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: 280,
          child: TextField(
            onChanged: (value) => setState(() => query = value),
            decoration: InputDecoration(
              hintText: 'Search patients',
              prefixIcon: const Icon(Icons.search_rounded),
              isDense: true,
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFFE4ECF5)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFFE4ECF5)),
              ),
            ),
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
            load();
          },
        ),
        IconButton(
          tooltip: 'Refresh',
          onPressed: loading ? null : load,
          icon: loading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.refresh_rounded),
        ),
      ],
    );
  }
}

class _StatCards extends StatelessWidget {
  const _StatCards({required this.patients, required this.days});

  final List<PatientSummary> patients;
  final int days;

  @override
  Widget build(BuildContext context) {
    final attention = patients.where((p) => p.needsAttention).length;
    final alerts =
        patients.fold<int>(0, (sum, p) => sum + (p.openAlerts ?? 0));
    final withStats = patients.where((p) => p.hasStats).toList();
    final averageTir = withStats.isEmpty
        ? null
        : withStats.fold<double>(0, (s, p) => s + p.timeInRangePct!) /
            withStats.length;

    return Wrap(
      spacing: 16,
      runSpacing: 16,
      children: [
        _StatCard(
          label: 'Patients',
          value: '${patients.length}',
          icon: Icons.people_alt_rounded,
          color: DiaMateTheme.primary,
        ),
        _StatCard(
          label: 'Need attention',
          value: '$attention',
          icon: Icons.priority_high_rounded,
          color: attention > 0 ? DiaMateTheme.danger : DiaMateTheme.success,
        ),
        _StatCard(
          label: 'Open alerts',
          value: '$alerts',
          icon: Icons.notifications_active_rounded,
          color: alerts > 0 ? DiaMateTheme.warning : DiaMateTheme.success,
        ),
        _StatCard(
          label: 'Average time in range ($days days)',
          value: averageTir == null ? '—' : '${averageTir.round()} %',
          icon: Icons.track_changes_rounded,
          color: averageTir == null || averageTir >= 70
              ? DiaMateTheme.success
              : DiaMateTheme.warning,
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 220,
      padding: const EdgeInsets.all(18),
      decoration: _cardDecoration,
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: DiaMateTheme.textPrimary,
                  ),
                ),
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    color: DiaMateTheme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PatientTable extends StatelessWidget {
  const _PatientTable({
    required this.patients,
    required this.days,
    required this.onOpen,
  });

  final List<PatientSummary> patients;
  final int days;
  final ValueChanged<PatientSummary>? onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: _cardDecoration,
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 760;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (wide) _HeaderRow(days: days),
              if (patients.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'No patient matches your search.',
                    style: TextStyle(color: DiaMateTheme.textSecondary),
                  ),
                ),
              for (final p in patients)
                _PatientRow(
                  patient: p,
                  wide: wide,
                  onTap: onOpen == null ? null : () => onOpen!(p),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({required this.days});

  final int days;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: DiaMateTheme.textSecondary,
    );
    return Container(
      color: const Color(0xFFF7FAFD),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(
        children: [
          const Expanded(flex: 4, child: Text('PATIENT', style: style)),
          const Expanded(flex: 3, child: Text('LAST GLUCOSE', style: style)),
          Expanded(
            flex: 5,
            child: Text('TIME IN RANGE ($days DAYS)', style: style),
          ),
          const Expanded(flex: 2, child: Text('ALERTS', style: style)),
        ],
      ),
    );
  }
}

class _PatientRow extends StatelessWidget {
  const _PatientRow({
    required this.patient,
    required this.wide,
    required this.onTap,
  });

  final PatientSummary patient;
  final bool wide;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cells = [
      _NameCell(patient: patient),
      _LastGlucoseCell(patient: patient),
      _TimeInRangeCell(patient: patient),
      _AlertsCell(patient: patient),
    ];

    return InkWell(
      onTap: onTap,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Color(0xFFEEF3F8))),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: wide
            ? Row(
                children: [
                  Expanded(flex: 4, child: cells[0]),
                  Expanded(flex: 3, child: cells[1]),
                  Expanded(
                    flex: 5,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 24),
                      child: cells[2],
                    ),
                  ),
                  Expanded(flex: 2, child: cells[3]),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: cells[0]),
                      cells[3],
                    ],
                  ),
                  const SizedBox(height: 10),
                  cells[1],
                  const SizedBox(height: 10),
                  cells[2],
                ],
              ),
      ),
    );
  }
}

class _NameCell extends StatelessWidget {
  const _NameCell({required this.patient});

  final PatientSummary patient;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          patient.name,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: DiaMateTheme.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            _Chip(text: patient.diabetesLabel),
            if (patient.needsAttention)
              const _Chip(
                text: 'Needs attention',
                color: DiaMateTheme.danger,
              ),
          ],
        ),
      ],
    );
  }
}

class _LastGlucoseCell extends StatelessWidget {
  const _LastGlucoseCell({required this.patient});

  final PatientSummary patient;

  @override
  Widget build(BuildContext context) {
    if (!patient.canViewGlucose) {
      return const _Muted('Glucose not shared');
    }
    final value = patient.lastGlucose;
    if (value == null) {
      return const _Muted('No readings yet');
    }
    final color =
        GlucoseColors.of(value, patient.targetMin, patient.targetMax);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '$value',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
              const TextSpan(
                text: ' mg/dL',
                style: TextStyle(
                  fontSize: 12,
                  color: DiaMateTheme.textSecondary,
                ),
              ),
            ],
          ),
        ),
        if (patient.lastGlucoseAt != null)
          Text(
            timeAgo(patient.lastGlucoseAt!),
            style: const TextStyle(
              fontSize: 12,
              color: DiaMateTheme.textSecondary,
            ),
          ),
      ],
    );
  }
}

class _TimeInRangeCell extends StatelessWidget {
  const _TimeInRangeCell({required this.patient});

  final PatientSummary patient;

  @override
  Widget build(BuildContext context) {
    if (!patient.canViewGlucose) {
      return const _Muted('—');
    }
    if (!patient.hasStats) {
      return const _Muted('No readings in this period');
    }
    final below = patient.timeBelowRangePct ?? 0;
    final inRange = patient.timeInRangePct ?? 0;
    final above = patient.timeAboveRangePct ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '${inRange.round()} %',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: inRange >= 70
                    ? DiaMateTheme.success
                    : DiaMateTheme.textPrimary,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'in range · ${patient.readings} readings',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  color: DiaMateTheme.textSecondary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Tooltip(
          message: 'Below ${below.round()} % · In range ${inRange.round()} % '
              '· Above ${above.round()} % '
              '(target ${patient.targetMin}–${patient.targetMax} mg/dL)',
          child: RangeBar(below: below, inRange: inRange, above: above),
        ),
      ],
    );
  }
}

/// Time below / in / above range as one stacked bar.
class RangeBar extends StatelessWidget {
  const RangeBar({
    super.key,
    required this.below,
    required this.inRange,
    required this.above,
    this.height = 8,
  });

  final double below;
  final double inRange;
  final double above;
  final double height;

  @override
  Widget build(BuildContext context) {
    int flex(double pct) => (pct * 10).round();
    final rest = 1000 - flex(below) - flex(inRange) - flex(above);

    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        // stretch: a ColoredBox without a child is only as tall as it must be,
        // which in a plain Row is 0 px, so the bar would not show at all.
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (flex(below) > 0)
              Expanded(
                flex: flex(below),
                child: const ColoredBox(color: GlucoseColors.below),
              ),
            if (flex(inRange) > 0)
              Expanded(
                flex: flex(inRange),
                child: const ColoredBox(color: GlucoseColors.inRange),
              ),
            if (flex(above) > 0)
              Expanded(
                flex: flex(above),
                child: const ColoredBox(color: GlucoseColors.above),
              ),
            if (rest > 0)
              Expanded(
                flex: rest,
                child: const ColoredBox(color: GlucoseColors.none),
              ),
          ],
        ),
      ),
    );
  }
}

class _AlertsCell extends StatelessWidget {
  const _AlertsCell({required this.patient});

  final PatientSummary patient;

  @override
  Widget build(BuildContext context) {
    final alerts = patient.openAlerts;
    if (alerts == null) {
      return const Tooltip(
        message: 'Alerts not shared',
        child: _Muted('—'),
      );
    }
    if (alerts == 0) {
      return const _Muted('None');
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: DiaMateTheme.danger.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          alerts == 1 ? '1 open' : '$alerts open',
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: DiaMateTheme.danger,
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.text, this.color = DiaMateTheme.textSecondary});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _Muted extends StatelessWidget {
  const _Muted(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(fontSize: 13, color: DiaMateTheme.textSecondary),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.text,
    this.action,
  });

  final IconData icon;
  final String title;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(32),
      decoration: _cardDecoration,
      child: Column(
        children: [
          Icon(icon, size: 40, color: DiaMateTheme.textSecondary),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: DiaMateTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: DiaMateTheme.textSecondary),
          ),
          if (action != null) ...[const SizedBox(height: 12), action!],
        ],
      ),
    );
  }
}

final _cardDecoration = BoxDecoration(
  color: Colors.white,
  borderRadius: BorderRadius.circular(18),
  border: Border.all(color: const Color(0xFFE4ECF5)),
);
