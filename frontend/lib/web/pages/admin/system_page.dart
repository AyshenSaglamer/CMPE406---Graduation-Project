import 'package:flutter/material.dart';

import '../../../data/admin_store.dart';
import '../../../services/api_exception.dart';
import '../../../theme/app_theme.dart';
import '../../widgets/panel_card.dart';
import 'admin_widgets.dart';

/// Screen names of the services GET /admin/system checks.
const serviceLabels = {
  'backend': 'Backend',
  'database': 'Database',
  'ai-service': 'AI service',
  'food-vision': 'Food vision service',
};

/// Admin: account and food counts, and whether each service answers.
class SystemPage extends StatefulWidget {
  const SystemPage({super.key, this.store});

  final AdminStore? store;

  @override
  State<SystemPage> createState() => _SystemPageState();
}

class _SystemPageState extends State<SystemPage> {
  SystemStatus? status;
  bool loading = true;
  String? error;

  AdminStore get store => widget.store ?? adminStore;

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
      final next = await store.system();
      if (!mounted) return;
      setState(() => status = next);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = status;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: MutedText(s == null
                  ? ''
                  : 'Checked at ${formatDateTime(s.checkedAt)}'),
            ),
            IconButton(
              tooltip: 'Check again',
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
        ),
        const SizedBox(height: 12),
        if (s == null)
          PanelCard(
            child: LoadState(
              loading: loading,
              error: error,
              empty: true,
              emptyText: '',
              onRetry: load,
              child: const SizedBox.shrink(),
            ),
          )
        else ...[
          if (error != null) ...[
            PanelCard(child: MutedText('Could not check again: $error')),
            const SizedBox(height: 16),
          ],
          _services(s),
          const SizedBox(height: 20),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              _stat('Accounts', '${s.usersTotal}', '${s.usersActive} active'),
              _stat('Foods', '${s.foodsTotal}',
                  '${s.foodsVerified} verified'),
            ],
          ),
          const SizedBox(height: 20),
          _roles(s),
        ],
      ],
    );
  }

  Widget _stat(String title, String value, String sub) {
    return Container(
      width: 220,
      padding: const EdgeInsets.all(20),
      decoration: panelCardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MutedText(title),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w700,
              color: DiaMateTheme.textPrimary,
            ),
          ),
          MutedText(sub),
        ],
      ),
    );
  }

  Widget _services(SystemStatus s) {
    final down = s.services.where((x) => !x.up).length;
    return PanelCard(
      title: 'Services',
      trailing: down == 0
          ? const StatusChip('All up', color: DiaMateTheme.success)
          : StatusChip('$down down', color: DiaMateTheme.danger),
      child: Column(
        children: [
          for (final service in s.services)
            TableRowBox(
              child: Row(
                children: [
                  Icon(
                    service.up
                        ? Icons.check_circle_rounded
                        : Icons.error_rounded,
                    color: service.up
                        ? DiaMateTheme.success
                        : DiaMateTheme.danger,
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      serviceLabels[service.name] ?? service.name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (service.responseTimeMs != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: MutedText('${service.responseTimeMs} ms'),
                    ),
                  service.up
                      ? const StatusChip('Up', color: DiaMateTheme.success)
                      : const StatusChip('Down', color: DiaMateTheme.danger),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _roles(SystemStatus s) {
    return PanelCard(
      title: 'Accounts by role',
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(flex: 3, child: HeaderText('ROLE')),
                Expanded(flex: 2, child: HeaderText('TOTAL')),
                Expanded(flex: 2, child: HeaderText('ACTIVE')),
                Expanded(flex: 2, child: HeaderText('DISABLED')),
              ],
            ),
          ),
          for (final r in s.byRole)
            TableRowBox(
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(adminRoleLabels[r.role] ?? r.role,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  Expanded(flex: 2, child: Text('${r.total}')),
                  Expanded(flex: 2, child: Text('${r.active}')),
                  Expanded(flex: 2, child: Text('${r.total - r.active}')),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
