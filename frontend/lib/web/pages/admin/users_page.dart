import 'package:flutter/material.dart';

import '../../../data/admin_store.dart';
import '../../../services/api_exception.dart';
import '../../../theme/app_theme.dart';
import '../../widgets/panel_card.dart';
import 'admin_widgets.dart';

/// Which accounts are listed by status.
enum AccountFilter {
  all('All', null),
  onlyActive('Active', true),
  onlyDisabled('Disabled', false);

  const AccountFilter(this.label, this.active);

  final String label;
  final bool? active;
}

/// Admin: every account, searched by name or email and filtered by role and
/// status; disable or enable one. Health data is never shown here.
class UsersPage extends StatefulWidget {
  const UsersPage({super.key, this.store});

  final AdminStore? store;

  @override
  State<UsersPage> createState() => _UsersPageState();
}

class _UsersPageState extends State<UsersPage> {
  final search = TextEditingController();
  String? role;
  AccountFilter status = AccountFilter.all;
  AdminPage<AdminUser>? result;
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
    search.dispose();
    super.dispose();
  }

  Future<void> load({int page = 0}) async {
    final request = ++_request;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final next = await store.users(
        q: search.text,
        role: role,
        active: status.active,
        page: page,
      );
      if (!mounted || request != _request) return;
      setState(() => result = next);
    } on ApiException catch (e) {
      if (!mounted || request != _request) return;
      setState(() => error = e.message);
    } finally {
      if (mounted && request == _request) setState(() => loading = false);
    }
  }

  void replace(AdminUser user) =>
      setState(() => result = result?.replacing(user, (u) => u.id));

  bool get filtered =>
      search.text.trim().isNotEmpty || role != null || status.active != null;

  @override
  Widget build(BuildContext context) {
    final current = result;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            PanelSearchField(
              controller: search,
              hint: 'Search by name or email',
              onSubmitted: (_) => load(),
            ),
            DropdownButton<String?>(
              value: role,
              hint: const Text('All roles'),
              underline: const SizedBox.shrink(),
              borderRadius: BorderRadius.circular(12),
              items: [
                const DropdownMenuItem(value: null, child: Text('All roles')),
                for (final e in adminRoleLabels.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (value) {
                setState(() => role = value);
                load();
              },
            ),
            SegmentedButton<AccountFilter>(
              showSelectedIcon: false,
              segments: [
                for (final f in AccountFilter.values)
                  ButtonSegment(value: f, label: Text(f.label)),
              ],
              selected: {status},
              onSelectionChanged: (selection) {
                setState(() => status = selection.first);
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
          title: 'Accounts',
          trailing: current == null || current.totalElements == 0
              ? null
              : Text(
                  '${current.totalElements} account'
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
                ? 'No account matches these filters.'
                : 'There are no accounts yet.',
            onRetry: load,
            child: current == null
                ? const SizedBox.shrink()
                : Column(
                    children: [
                      AccountTable(
                        users: current.items,
                        store: store,
                        onChanged: replace,
                      ),
                      Pager(page: current, onPage: (p) => load(page: p)),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}
