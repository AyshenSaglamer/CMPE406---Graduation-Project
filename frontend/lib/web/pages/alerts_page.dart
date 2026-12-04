import 'package:flutter/material.dart';

import '../../data/alert_store.dart';
import '../../data/patient_detail_store.dart';
import '../../data/recommendation_store.dart';
import '../../services/api_exception.dart';
import '../../theme/app_theme.dart';
import '../widgets/alert_row.dart';
import '../widgets/panel_card.dart';
import 'patient_detail_page.dart';

/// The doctor panel's Alerts section: the alerts of every patient who shares
/// them, or one patient's page opened from an alert.
class AlertsSection extends StatefulWidget {
  const AlertsSection({
    super.key,
    this.alertStore,
    this.detailStore,
    this.notesStore,
  });

  final AlertStore? alertStore;
  final PatientDetailStore? detailStore;
  final RecommendationStore? notesStore;

  @override
  State<AlertsSection> createState() => _AlertsSectionState();
}

class _AlertsSectionState extends State<AlertsSection> {
  CareTeamPatient? open;

  @override
  Widget build(BuildContext context) {
    final current = open;
    if (current != null) {
      return PatientDetailPage(
        key: ValueKey(current.id),
        patientId: current.id,
        name: current.name,
        store: widget.detailStore,
        notesStore: widget.notesStore,
        backLabel: 'All alerts',
        onBack: () => setState(() => open = null),
      );
    }
    return AlertsPage(
      store: widget.alertStore,
      onOpen: (patient) => setState(() => open = patient),
    );
  }
}

/// Which alerts are listed.
enum AlertFilter {
  open('Open', PatientAlert.open),
  seen('Seen', PatientAlert.acknowledged),
  all('All', null);

  const AlertFilter(this.label, this.status);

  final String label;

  /// The backend's status filter; null = every status.
  final String? status;
}

/// Alerts of all the doctor's patients, newest first (GET /care-team/alerts):
/// filter Open / Seen / All, mark seen or resolve, open the patient.
class AlertsPage extends StatefulWidget {
  const AlertsPage({super.key, this.store, required this.onOpen});

  /// Defaults to the app's [alertStore].
  final AlertStore? store;
  final ValueChanged<CareTeamPatient> onOpen;

  @override
  State<AlertsPage> createState() => _AlertsPageState();
}

class _AlertsPageState extends State<AlertsPage> {
  AlertFilter filter = AlertFilter.open;
  List<CareTeamAlert> alerts = const [];
  bool loading = true;
  String? error;
  final busy = <int>{};
  int _request = 0;

  AlertStore get store => widget.store ?? alertStore;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final request = ++_request;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await store.careTeamAlerts(status: filter.status);
      if (!mounted || request != _request) return;
      setState(() => alerts = result);
    } on ApiException catch (e) {
      if (!mounted || request != _request) return;
      setState(() => error = e.message);
    } finally {
      if (mounted && request == _request) setState(() => loading = false);
    }
  }

  /// The alert stays in the list with its new status until the next reload,
  /// so it does not jump away under the doctor's mouse.
  Future<void> change(CareTeamAlert item, String status) async {
    setState(() => busy.add(item.alert.id));
    try {
      final updated =
          await store.changeStatus(item.patient.id, item.alert.id, status);
      if (!mounted) return;
      setState(() {
        alerts = [
          for (final a in alerts)
            a.alert.id == updated.id ? CareTeamAlert(a.patient, updated) : a,
        ];
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => busy.remove(item.alert.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final openCount =
        alerts.where((a) => a.alert.status == PatientAlert.open).length;
    final critical = alerts
        .where((a) => !a.alert.isClosed && a.alert.isCritical)
        .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SegmentedButton<AlertFilter>(
              showSelectedIcon: false,
              segments: [
                for (final f in AlertFilter.values)
                  ButtonSegment(value: f, label: Text(f.label)),
              ],
              selected: {filter},
              onSelectionChanged: (selection) {
                setState(() => filter = selection.first);
                load();
              },
            ),
            IconButton(
              tooltip: 'Refresh',
              onPressed: loading ? null : load,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        const SizedBox(height: 20),
        PanelCard(
          title: switch (filter) {
            AlertFilter.open => 'Open alerts',
            AlertFilter.seen => 'Seen, not resolved yet',
            AlertFilter.all => 'All alerts',
          },
          trailing: alerts.isEmpty
              ? null
              : Text(
                  [
                    '${alerts.length} alert${alerts.length == 1 ? '' : 's'}',
                    if (filter != AlertFilter.open && openCount > 0)
                      '$openCount open',
                    if (critical > 0) '$critical urgent',
                  ].join(' · '),
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: critical > 0
                        ? DiaMateTheme.danger
                        : DiaMateTheme.textSecondary,
                  ),
                ),
          child: _body(),
        ),
      ],
    );
  }

  Widget _body() {
    if (loading && alerts.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (error != null) {
      return Row(
        children: [
          Expanded(child: MutedText(error!)),
          TextButton(onPressed: load, child: const Text('Try again')),
        ],
      );
    }
    if (alerts.isEmpty) {
      return MutedText(switch (filter) {
        AlertFilter.open => 'No open alerts. All your patients are fine.',
        AlertFilter.seen => 'No alerts waiting to be resolved.',
        AlertFilter.all => 'Your patients have no alerts yet.',
      });
    }
    return Column(
      children: [
        for (final item in alerts)
          AlertRow(
            alert: item.alert,
            busy: busy.contains(item.alert.id),
            onChange: (status) => change(item, status),
            patientName: item.patient.name,
            onOpenPatient: () => widget.onOpen(item.patient),
          ),
      ],
    );
  }
}
