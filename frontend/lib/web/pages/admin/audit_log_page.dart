import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/admin_store.dart';
import '../../../services/api_exception.dart';
import '../../../theme/app_theme.dart';
import '../../widgets/panel_card.dart';
import 'admin_widgets.dart';

/// The actions the backend writes (AuditService), grouped for the filter.
const auditActions = <String>[
  'LOGIN',
  'LOGIN_FAILED',
  'ACCOUNT_LOCKED',
  'LOGOUT',
  'REFRESH_TOKEN_REUSED',
  'PASSWORD_CHANGED',
  'PASSWORD_RESET_REQUESTED',
  'PASSWORD_RESET',
  'ACCESS_DENIED',
  'REGISTER',
  'CLINICIAN_CREATED',
  'ADMIN_SEEDED',
  'ACCOUNT_STATUS_CHANGED',
  'VIEW_PATIENT_DATA',
  'HEALTH_LOG_CREATED',
  'HEALTH_LOG_UPDATED',
  'HEALTH_LOG_DELETED',
  'ALERT_STATUS_CHANGED',
  'CARE_INVITED',
  'CARE_ACCEPTED',
  'CARE_DECLINED',
  'CARE_PERMISSIONS_CHANGED',
  'CARE_REVOKED',
  'CARE_INVITE_REFUSED',
  'DEPENDENT_CREATED',
  'DEPENDENT_UPDATED',
  'FOOD_CREATED',
  'FOOD_UPDATED',
  'FOOD_VERIFIED',
  'FOOD_UNVERIFIED',
  'AUDIT_LOG_VIEWED',
];

/// Which rows are listed by result.
enum AuditResult {
  all('All', null),
  succeeded('Succeeded', true),
  failed('Failed', false);

  const AuditResult(this.label, this.success);

  final String label;
  final bool? success;
}

/// Admin: the audit trail, newest first, of the last 14 days (the backend's
/// default), filtered by user id, action and result. Never shows passwords,
/// tokens or health values: the backend does not store them.
class AuditLogPage extends StatefulWidget {
  const AuditLogPage({super.key, this.store});

  final AdminStore? store;

  @override
  State<AuditLogPage> createState() => _AuditLogPageState();
}

class _AuditLogPageState extends State<AuditLogPage> {
  final userId = TextEditingController();
  String? action;
  AuditResult result = AuditResult.all;
  AdminPage<AuditEntry>? page;
  bool loading = true;
  String? error;
  int _request = 0;

  AdminStore get store => widget.store ?? adminStore;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    userId.dispose();
    super.dispose();
  }

  Future<void> load({int page = 0}) async {
    final request = ++_request;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final next = await store.auditLogs(
        userId: int.tryParse(userId.text.trim()),
        action: action,
        success: result.success,
        page: page,
      );
      if (!mounted || request != _request) return;
      setState(() => this.page = next);
    } on ApiException catch (e) {
      if (!mounted || request != _request) return;
      setState(() => error = e.message);
    } finally {
      if (mounted && request == _request) setState(() => loading = false);
    }
  }

  bool get filtered =>
      userId.text.trim().isNotEmpty || action != null || result.success != null;

  @override
  Widget build(BuildContext context) {
    final current = page;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 140,
              child: TextField(
                controller: userId,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onSubmitted: (_) => load(),
                decoration: const InputDecoration(
                  labelText: 'User id',
                  isDense: true,
                  filled: true,
                  fillColor: Colors.white,
                ),
              ),
            ),
            DropdownButton<String?>(
              value: action,
              hint: const Text('All actions'),
              underline: const SizedBox.shrink(),
              borderRadius: BorderRadius.circular(12),
              menuMaxHeight: 400,
              items: [
                const DropdownMenuItem(value: null, child: Text('All actions')),
                for (final a in auditActions)
                  DropdownMenuItem(value: a, child: Text(a)),
              ],
              onChanged: (value) {
                setState(() => action = value);
                load();
              },
            ),
            SegmentedButton<AuditResult>(
              showSelectedIcon: false,
              segments: [
                for (final r in AuditResult.values)
                  ButtonSegment(value: r, label: Text(r.label)),
              ],
              selected: {result},
              onSelectionChanged: (selection) {
                setState(() => result = selection.first);
                load();
              },
            ),
            IconButton(
              tooltip: 'Refresh',
              onPressed: loading ? null : () => load(page: current?.page ?? 0),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        const SizedBox(height: 20),
        PanelCard(
          title: 'Last 14 days',
          trailing: current == null || current.totalElements == 0
              ? null
              : Text(
                  '${current.totalElements} record'
                  '${current.totalElements == 1 ? '' : 's'}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: DiaMateTheme.textSecondary,
                  ),
                ),
          child: LoadState(
            loading: loading,
            error: error,
            empty: current == null || current.items.isEmpty,
            emptyText: filtered
                ? 'No record matches these filters in the last 14 days.'
                : 'No records in the last 14 days.',
            onRetry: load,
            child: current == null
                ? const SizedBox.shrink()
                : Column(
                    children: [
                      _header(),
                      for (final entry in current.items) _row(entry),
                      Pager(page: current, onPage: (p) => load(page: p)),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  Widget _header() {
    return const Padding(
      padding: EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(flex: 3, child: HeaderText('TIME')),
          Expanded(flex: 4, child: HeaderText('ACTION')),
          Expanded(flex: 2, child: HeaderText('USER')),
          Expanded(flex: 2, child: HeaderText('PATIENT')),
          Expanded(flex: 3, child: HeaderText('TARGET')),
          Expanded(flex: 2, child: HeaderText('RESULT')),
          Expanded(flex: 5, child: HeaderText('DETAILS')),
          Expanded(flex: 3, child: HeaderText('IP')),
        ],
      ),
    );
  }

  Widget _row(AuditEntry e) {
    final target = [
      ?e.entityType,
      if (e.entityId != null) '#${e.entityId}',
    ].join(' ');
    final details =
        e.details.entries.map((d) => '${d.key}: ${d.value}').join(', ');
    return TableRowBox(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 3, child: Text(formatDateTime(e.at))),
          Expanded(
            flex: 4,
            // A zero-width space after each _ lets a long name wrap there
            // (AUDIT_LOG_ / VIEWED), not in the middle of a word.
            child: Text(e.action.replaceAll('_', '_\u200B'),
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          Expanded(flex: 2, child: Text(e.userId?.toString() ?? '—')),
          Expanded(flex: 2, child: Text(e.patientId?.toString() ?? '—')),
          Expanded(
              flex: 3, child: MutedText(target.isEmpty ? '—' : target)),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerLeft,
              child: e.success
                  ? const StatusChip('OK', color: DiaMateTheme.success)
                  : const StatusChip('Failed', color: DiaMateTheme.danger),
            ),
          ),
          Expanded(
            flex: 5,
            child: MutedText(details.isEmpty ? '—' : details),
          ),
          Expanded(flex: 3, child: MutedText(e.ipAddress ?? '—')),
        ],
      ),
    );
  }
}
