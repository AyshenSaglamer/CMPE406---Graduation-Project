import 'package:flutter/material.dart';

import '../../data/alert_store.dart';
import '../../data/care_patients_store.dart';
import '../../data/patient_detail_store.dart';
import '../../data/recommendation_store.dart';
import '../../services/api_exception.dart';
import '../../theme/app_theme.dart';
import '../widgets/glucose_trend_chart.dart';
import '../widgets/notes_card.dart';
import '../widgets/panel_card.dart';
import 'patients_page.dart' show RangeBar, GlucoseColors, timeAgo;

/// One patient for their doctor: who they are and what they share, glucose
/// statistics and chart for a period, notes to the patient, alerts (mark seen
/// / resolve) and the meals, insulin and activity they logged. Every data part
/// follows the patient's permissions; what is not shared says so. Notes need
/// no permission: any doctor on the care team writes them.
class PatientDetailPage extends StatefulWidget {
  const PatientDetailPage({
    super.key,
    required this.patientId,
    required this.name,
    required this.onBack,
    this.store,
    this.notesStore,
    this.now,
  });

  final int patientId;

  /// Shown while the patient loads.
  final String name;
  final VoidCallback onBack;

  /// Defaults to the app's [patientDetailStore]; tests pass their own.
  final PatientDetailStore? store;

  /// Defaults to the app's [recommendationStore].
  final RecommendationStore? notesStore;

  /// Fixed "now" for tests.
  final DateTime? now;

  @override
  State<PatientDetailPage> createState() => _PatientDetailPageState();
}

class _PatientDetailPageState extends State<PatientDetailPage> {
  static const periods = [7, 14, 30, 90];

  int days = 14;
  bool loading = true;
  String? error;
  CarePatient? patient;
  PatientLogs logs = const PatientLogs();
  List<PatientAlert> alerts = const [];
  late DateTime to;

  /// Alerts whose status change is on its way.
  final busyAlerts = <int>{};

  PatientDetailStore get store => widget.store ?? patientDetailStore;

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
      final now = widget.now ?? DateTime.now();
      final p = await store.patient(widget.patientId);
      final results = await Future.wait([
        store.logs(p, days: days, now: now),
        store.alerts(p),
      ]);
      if (!mounted) return;
      setState(() {
        to = now;
        patient = p;
        logs = results[0] as PatientLogs;
        alerts = results[1] as List<PatientAlert>;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => error = e.statusCode == 404
          ? 'This patient no longer shares their data with you.'
          : e.message);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> changeAlert(PatientAlert alert, String status) async {
    setState(() => busyAlerts.add(alert.id));
    try {
      final updated =
          await store.changeAlertStatus(widget.patientId, alert.id, status);
      if (!mounted) return;
      setState(() {
        alerts = [for (final a in alerts) a.id == updated.id ? updated : a];
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => busyAlerts.remove(alert.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = patient;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: widget.onBack,
            icon: const Icon(Icons.arrow_back_rounded, size: 18),
            label: const Text('All patients'),
          ),
        ),
        const SizedBox(height: 8),
        if (p == null && loading)
          const Padding(
            padding: EdgeInsets.all(48),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (error != null)
          PanelCard(
            child: Column(
              children: [
                const Icon(Icons.cloud_off_rounded,
                    size: 40, color: DiaMateTheme.textSecondary),
                const SizedBox(height: 12),
                Text(
                  'Could not load ${widget.name}',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Text(error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: DiaMateTheme.textSecondary)),
                const SizedBox(height: 12),
                TextButton(onPressed: load, child: const Text('Try again')),
              ],
            ),
          )
        else if (p != null) ...[
          _Header(patient: p),
          const SizedBox(height: 20),
          _toolbar(),
          const SizedBox(height: 20),
          _glucoseSection(p),
          const SizedBox(height: 20),
          NotesCard(patientId: p.id, store: widget.notesStore),
          const SizedBox(height: 20),
          LayoutBuilder(builder: (context, constraints) {
            final alertsCard = _AlertsCard(
              patient: p,
              alerts: alerts,
              busy: busyAlerts,
              onChange: changeAlert,
            );
            final logsCard = _LogsCard(patient: p, logs: logs);
            if (constraints.maxWidth < 1000) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [alertsCard, const SizedBox(height: 20), logsCard],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: alertsCard),
                const SizedBox(width: 20),
                Expanded(child: logsCard),
              ],
            );
          }),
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

  Widget _glucoseSection(CarePatient p) {
    if (!p.canViewGlucose) {
      return const PanelCard(
        title: 'Glucose',
        child: MutedText('This patient does not share their glucose readings '
            'with you.'),
      );
    }
    final stats = GlucoseStats.of(logs.glucose,
        targetMin: p.targetMin, targetMax: p.targetMax);
    if (stats == null) {
      return PanelCard(
        title: 'Glucose',
        child: MutedText('No glucose readings in the last $days days.'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StatsRow(stats: stats, days: days),
        const SizedBox(height: 20),
        PanelCard(
          title: 'Glucose, last $days days',
          trailing: Text(
            'Green band: target ${p.targetMin}–${p.targetMax} mg/dL',
            style: const TextStyle(
                fontSize: 12, color: DiaMateTheme.textSecondary),
          ),
          child: GlucoseTrendChart(
            readings: logs.glucose,
            from: to.subtract(Duration(days: days)),
            to: to,
            targetMin: p.targetMin,
            targetMax: p.targetMax,
          ),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.patient});

  final CarePatient patient;

  @override
  Widget build(BuildContext context) {
    final p = patient;
    final initials = [p.firstName, p.lastName]
        .where((s) => s.isNotEmpty)
        .map((s) => s[0].toUpperCase())
        .join();
    final shared = <String, bool>{
      'Glucose': p.canViewGlucose,
      'Meals': p.canViewMeals,
      'Insulin & medications': p.canViewMedications,
      'Activity': p.canViewActivity,
      'Alerts': p.canReceiveAlerts,
      'Reports': p.canViewReports,
    };

    return PanelCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: const Color(0xFFEAF5FF),
            child: Text(
              initials.isEmpty ? '?' : initials,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: DiaMateTheme.primary,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.name,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: DiaMateTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    p.diabetesLabel,
                    if (p.ageYears != null) '${p.ageYears} years',
                    if (p.canViewGlucose)
                      'Target ${p.targetMin}–${p.targetMax} mg/dL',
                  ].join(' · '),
                  style: const TextStyle(color: DiaMateTheme.textSecondary),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final entry in shared.entries)
                      _ShareChip(label: entry.key, shared: entry.value),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ShareChip extends StatelessWidget {
  const _ShareChip({required this.label, required this.shared});

  final String label;
  final bool shared;

  @override
  Widget build(BuildContext context) {
    final color = shared ? DiaMateTheme.success : DiaMateTheme.textSecondary;
    return Tooltip(
      message: shared ? 'Shared with you' : 'Not shared with you',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: shared ? 0.12 : 0.08),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(shared ? Icons.check_rounded : Icons.block_rounded,
                size: 13, color: color),
            const SizedBox(width: 4),
            Text(label,
                style: TextStyle(
                    fontSize: 11, fontWeight: FontWeight.w600, color: color)),
          ],
        ),
      ),
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.stats, required this.days});

  final GlucoseStats stats;
  final int days;

  @override
  Widget build(BuildContext context) {
    final s = stats;
    return Wrap(
      spacing: 16,
      runSpacing: 16,
      children: [
        _Stat(
          label: 'Time in range',
          value: '${s.timeInRangePct.round()} %',
          hint: 'Target: over 70 %',
          ok: s.timeInRangePct >= 70,
          extra: RangeBar(
            below: s.timeBelowRangePct,
            inRange: s.timeInRangePct,
            above: s.timeAboveRangePct,
          ),
        ),
        _Stat(
          label: 'Below range',
          value: '${s.timeBelowRangePct.round()} %',
          hint: 'Target: under 4 %',
          ok: s.timeBelowRangePct < 4,
        ),
        _Stat(
          label: 'Above range',
          value: '${s.timeAboveRangePct.round()} %',
          hint: 'Target: under 25 %',
          ok: s.timeAboveRangePct <= 25,
        ),
        _Stat(
          label: 'Average glucose',
          value: '${s.mean.round()} mg/dL',
          hint: '${s.readings} readings · ${s.min.round()}–${s.max.round()}',
        ),
        _Stat(
          label: 'GMI (estimated HbA1c)',
          value: '${s.gmiPct.toStringAsFixed(1)} %',
          hint: 'From the average glucose',
        ),
        if (s.cvPct != null)
          _Stat(
            label: 'Variability (CV)',
            value: '${s.cvPct!.round()} %',
            hint: 'Target: 36 % or less',
            ok: s.cvPct! <= 36,
          ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.label,
    required this.value,
    required this.hint,
    this.ok,
    this.extra,
  });

  final String label;
  final String value;
  final String hint;

  /// Green when met, amber when not, neutral when there is no target.
  final bool? ok;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final color = ok == null
        ? DiaMateTheme.textPrimary
        : (ok! ? DiaMateTheme.success : DiaMateTheme.warning);
    return Container(
      width: 200,
      padding: const EdgeInsets.all(16),
      decoration: panelCardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(
                  fontSize: 12, color: DiaMateTheme.textSecondary)),
          const SizedBox(height: 6),
          Text(value,
              style: TextStyle(
                  fontSize: 22, fontWeight: FontWeight.w700, color: color)),
          const SizedBox(height: 4),
          Text(hint,
              style: const TextStyle(
                  fontSize: 11, color: DiaMateTheme.textSecondary)),
          if (extra != null) ...[const SizedBox(height: 8), extra!],
        ],
      ),
    );
  }
}

class _AlertsCard extends StatelessWidget {
  const _AlertsCard({
    required this.patient,
    required this.alerts,
    required this.busy,
    required this.onChange,
  });

  static const int shown = 20;

  final CarePatient patient;
  final List<PatientAlert> alerts;
  final Set<int> busy;
  final void Function(PatientAlert alert, String status) onChange;

  @override
  Widget build(BuildContext context) {
    final open = alerts.where((a) => a.status == PatientAlert.open).length;
    return PanelCard(
      title: 'Alerts',
      trailing: open > 0
          ? Text('$open open',
              style: const TextStyle(
                  fontWeight: FontWeight.w600, color: DiaMateTheme.danger))
          : null,
      child: !patient.canReceiveAlerts
          ? const MutedText('This patient does not share their alerts with you.')
          : alerts.isEmpty
              ? const MutedText('No alerts.')
              : Column(
                  children: [
                    for (final a in alerts.take(shown))
                      _AlertRow(
                        alert: a,
                        busy: busy.contains(a.id),
                        onChange: (status) => onChange(a, status),
                      ),
                  ],
                ),
    );
  }
}

class _AlertRow extends StatelessWidget {
  const _AlertRow({
    required this.alert,
    required this.busy,
    required this.onChange,
  });

  final PatientAlert alert;
  final bool busy;
  final ValueChanged<String> onChange;

  @override
  Widget build(BuildContext context) {
    final a = alert;
    final color = a.isCritical ? DiaMateTheme.danger : DiaMateTheme.warning;
    final statusLabel = switch (a.status) {
      PatientAlert.open => 'Open',
      PatientAlert.acknowledged => 'Seen',
      PatientAlert.resolved => 'Resolved',
      _ => 'Dismissed',
    };

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(
            a.isClosed
                ? Icons.check_circle_outline_rounded
                : Icons.warning_amber_rounded,
            color: a.isClosed ? DiaMateTheme.textSecondary : color,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  a.valueMgdl == null
                      ? a.typeLabel
                      : '${a.typeLabel} · ${a.valueMgdl!.round()} mg/dL',
                  style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: DiaMateTheme.textPrimary),
                ),
                Text(
                  '${timeAgo(a.triggeredAt.toLocal())} · $statusLabel',
                  style: const TextStyle(
                      fontSize: 12, color: DiaMateTheme.textSecondary),
                ),
              ],
            ),
          ),
          if (busy)
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else if (!a.isClosed) ...[
            if (a.status == PatientAlert.open)
              TextButton(
                onPressed: () => onChange(PatientAlert.acknowledged),
                child: const Text('Mark seen'),
              ),
            TextButton(
              onPressed: () => onChange(PatientAlert.resolved),
              child: const Text('Resolve'),
            ),
          ],
        ],
      ),
    );
  }
}

/// One meal, insulin dose or activity on the timeline.
class _LogEntry {
  const _LogEntry(this.time, this.icon, this.color, this.title, this.detail);

  final DateTime time;
  final IconData icon;
  final Color color;
  final String title;
  final String detail;
}

class _LogsCard extends StatelessWidget {
  const _LogsCard({required this.patient, required this.logs});

  static const int shown = 30;

  final CarePatient patient;
  final PatientLogs logs;

  String _number(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final p = patient;
    final entries = <_LogEntry>[
      for (final m in logs.meals)
        _LogEntry(
          m.time,
          Icons.restaurant_rounded,
          GlucoseColors.above,
          m.carbsG == null ? m.mealType : '${m.mealType} · ${_number(m.carbsG!)} g carbs',
          m.description ?? '',
        ),
      for (final i in logs.insulin)
        _LogEntry(
          i.time,
          Icons.vaccines_rounded,
          DiaMateTheme.primary,
          '${_number(i.doseUnits)} units insulin',
          i.type,
        ),
      for (final a in logs.activity)
        _LogEntry(
          a.time,
          Icons.directions_run_rounded,
          GlucoseColors.inRange,
          a.activityType,
          a.durationMinutes == null ? '' : '${_number(a.durationMinutes!)} min',
        ),
    ]..sort((a, b) => b.time.compareTo(a.time));

    final notShared = [
      if (!p.canViewMeals) 'meals',
      if (!p.canViewMedications) 'insulin',
      if (!p.canViewActivity) 'activity',
    ];

    return PanelCard(
      title: 'Meals, insulin and activity',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (notShared.length == 3)
            const MutedText('This patient shares none of these with you.')
          else if (entries.isEmpty)
            const MutedText('Nothing logged in this period.')
          else
            for (final e in entries.take(shown))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: e.color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(e.icon, size: 18, color: e.color),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(e.title,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: DiaMateTheme.textPrimary)),
                          if (e.detail.isNotEmpty)
                            Text(e.detail,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 12,
                                    color: DiaMateTheme.textSecondary)),
                        ],
                      ),
                    ),
                    Text(timeAgo(e.time),
                        style: const TextStyle(
                            fontSize: 12, color: DiaMateTheme.textSecondary)),
                  ],
                ),
              ),
          if (notShared.isNotEmpty && notShared.length < 3) ...[
            const SizedBox(height: 8),
            MutedText('Not shared: ${notShared.join(', ')}.'),
          ],
        ],
      ),
    );
  }
}
