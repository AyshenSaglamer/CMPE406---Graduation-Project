import 'package:flutter/material.dart';

import '../../../data/admin_store.dart';
import '../../../services/api_exception.dart';
import '../../../theme/app_theme.dart';
import '../../widgets/panel_card.dart';

/// "06.12.2026 14:05" in local time.
String formatDateTime(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(t.day)}.${two(t.month)}.${t.year} ${two(t.hour)}:${two(t.minute)}';
}

const _border = Color(0xFFE4ECF5);

/// The panel's white search / filter text field.
class PanelSearchField extends StatelessWidget {
  const PanelSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onSubmitted,
    this.width = 280,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onSubmitted;
  final double width;

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder outline() => OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: _border),
        );
    return SizedBox(
      width: width,
      child: TextField(
        controller: controller,
        onSubmitted: onSubmitted,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: hint,
          prefixIcon: const Icon(Icons.search_rounded),
          isDense: true,
          filled: true,
          fillColor: Colors.white,
          border: outline(),
          enabledBorder: outline(),
        ),
      ),
    );
  }
}

/// A small coloured label: "Active", "Disabled", "Verified" and the like.
class StatusChip extends StatelessWidget {
  const StatusChip(this.label, {super.key, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.fade,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

/// "1–50 of 230" with previous / next page buttons.
class Pager extends StatelessWidget {
  const Pager({super.key, required this.page, required this.onPage});

  final AdminPage<Object?> page;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context) {
    if (page.totalElements == 0) return const SizedBox.shrink();
    final first = page.page * page.size + 1;
    final last = first + page.items.length - 1;
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        MutedText('$first–$last of ${page.totalElements}'),
        const SizedBox(width: 8),
        IconButton(
          tooltip: 'Previous page',
          onPressed: page.hasPrevious ? () => onPage(page.page - 1) : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        IconButton(
          tooltip: 'Next page',
          onPressed: page.hasNext ? () => onPage(page.page + 1) : null,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }
}

/// Spinner, error with "Try again", empty text, or [child].
class LoadState extends StatelessWidget {
  const LoadState({
    super.key,
    required this.loading,
    required this.error,
    required this.empty,
    required this.emptyText,
    required this.onRetry,
    required this.child,
  });

  final bool loading;
  final String? error;
  final bool empty;
  final String emptyText;
  final VoidCallback onRetry;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (loading && empty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (error != null) {
      return Row(
        children: [
          Expanded(child: MutedText(error!)),
          TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      );
    }
    if (empty) return MutedText(emptyText);
    return child;
  }
}

/// A table header cell.
class HeaderText extends StatelessWidget {
  const HeaderText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: DiaMateTheme.textSecondary,
      ),
    );
  }
}

/// A row of a panel table, with a thin line above it.
class TableRowBox extends StatelessWidget {
  const TableRowBox({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: _border)),
      ),
      child: child,
    );
  }
}

void showPanelMessage(BuildContext context, String text) {
  ScaffoldMessenger.maybeOf(context)
      ?.showSnackBar(SnackBar(content: Text(text)));
}

/// Asks before an action; true when the admin confirmed.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirm,
  bool dangerous = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: dangerous
              ? FilledButton.styleFrom(backgroundColor: DiaMateTheme.danger)
              : null,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirm),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Accounts with an Enable / Disable button each. Disabling asks first; the
/// row updates in place.
class AccountTable extends StatefulWidget {
  const AccountTable({
    super.key,
    required this.users,
    required this.store,
    required this.onChanged,
    this.showRole = true,
  });

  final List<AdminUser> users;
  final AdminStore store;
  final ValueChanged<AdminUser> onChanged;
  final bool showRole;

  @override
  State<AccountTable> createState() => _AccountTableState();
}

class _AccountTableState extends State<AccountTable> {
  final busy = <int>{};

  Future<void> toggle(AdminUser user) async {
    final enable = !user.active;
    if (!enable) {
      final ok = await confirmAction(
        context,
        title: 'Disable ${user.name}?',
        message: 'They will be signed out everywhere and cannot sign in '
            'until the account is enabled again. Their data is kept.',
        confirm: 'Disable',
        dangerous: true,
      );
      if (!ok || !mounted) return;
    }
    setState(() => busy.add(user.id));
    try {
      final updated = await widget.store.setActive(user.id, enable);
      if (!mounted) return;
      widget.onChanged(updated);
      showPanelMessage(context,
          '${updated.name} is ${updated.active ? 'enabled' : 'disabled'}.');
    } on ApiException catch (e) {
      if (mounted) showPanelMessage(context, e.message);
    } finally {
      if (mounted) setState(() => busy.remove(user.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              const Expanded(flex: 3, child: HeaderText('NAME')),
              const Expanded(flex: 4, child: HeaderText('EMAIL')),
              if (widget.showRole)
                const Expanded(flex: 2, child: HeaderText('ROLE')),
              const Expanded(flex: 2, child: HeaderText('LAST SIGN-IN')),
              const Expanded(flex: 2, child: HeaderText('STATUS')),
              const SizedBox(width: 110),
            ],
          ),
        ),
        for (final user in widget.users)
          TableRowBox(
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Text(
                    user.demo ? '${user.name} (demo)' : user.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: Text(user.email ?? '—',
                      overflow: TextOverflow.ellipsis),
                ),
                if (widget.showRole)
                  Expanded(flex: 2, child: Text(user.roleLabel)),
                Expanded(
                  flex: 2,
                  child: MutedText(user.lastLoginAt == null
                      ? 'Never'
                      : formatDateTime(user.lastLoginAt!)),
                ),
                Expanded(
                  flex: 2,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: user.active
                        ? const StatusChip('Active',
                            color: DiaMateTheme.success)
                        : const StatusChip('Disabled',
                            color: DiaMateTheme.danger),
                  ),
                ),
                SizedBox(
                  width: 110,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: busy.contains(user.id)
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : TextButton(
                            onPressed: () => toggle(user),
                            style: user.active
                                ? TextButton.styleFrom(
                                    foregroundColor: DiaMateTheme.danger)
                                : null,
                            child: Text(user.active ? 'Disable' : 'Enable'),
                          ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
