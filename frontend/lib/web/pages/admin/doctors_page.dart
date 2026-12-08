import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/admin_store.dart';
import '../../../services/api_exception.dart';
import '../../../theme/app_theme.dart';
import '../../widgets/panel_card.dart';
import 'admin_widgets.dart';

/// A random temporary password: 12 letters and digits, no look-alikes.
String generateTemporaryPassword([Random? random]) {
  const chars = 'abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final r = random ?? Random.secure();
  return List.generate(12, (_) => chars[r.nextInt(chars.length)]).join();
}

/// Admin: open doctor accounts (doctors cannot sign up themselves) and list,
/// disable or enable them.
class DoctorsPage extends StatefulWidget {
  const DoctorsPage({super.key, this.store});

  /// Defaults to the app's [adminStore]; tests pass their own.
  final AdminStore? store;

  @override
  State<DoctorsPage> createState() => _DoctorsPageState();
}

class _DoctorsPageState extends State<DoctorsPage> {
  final search = TextEditingController();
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
      final page0 = await store.users(
          q: search.text, role: 'CLINICIAN', page: page);
      if (!mounted || request != _request) return;
      setState(() => result = page0);
    } on ApiException catch (e) {
      if (!mounted || request != _request) return;
      setState(() => error = e.message);
    } finally {
      if (mounted && request == _request) setState(() => loading = false);
    }
  }

  void replace(AdminUser user) =>
      setState(() => result = result?.replacing(user, (u) => u.id));

  @override
  Widget build(BuildContext context) {
    final current = result;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AddDoctorCard(store: store, onCreated: (_) => load()),
        const SizedBox(height: 20),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            PanelSearchField(
              controller: search,
              hint: 'Search doctors by name or email',
              onSubmitted: (_) => load(),
            ),
            IconButton(
              tooltip: 'Refresh',
              onPressed: loading ? null : () => load(page: current?.page ?? 0),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        const SizedBox(height: 16),
        PanelCard(
          title: 'Doctors',
          trailing: current == null || current.totalElements == 0
              ? null
              : Text(
                  '${current.totalElements} doctor'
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
            emptyText: search.text.trim().isEmpty
                ? 'No doctor accounts yet. Add one above.'
                : 'No doctor matches "${search.text.trim()}".',
            onRetry: load,
            child: current == null
                ? const SizedBox.shrink()
                : Column(
                    children: [
                      AccountTable(
                        users: current.items,
                        store: store,
                        showRole: false,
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

/// The "Add a doctor" form. On success the temporary password stays on screen
/// to be handed to the doctor; it is not shown again.
class AddDoctorCard extends StatefulWidget {
  const AddDoctorCard({super.key, required this.store, required this.onCreated});

  final AdminStore store;
  final ValueChanged<AdminUser> onCreated;

  @override
  State<AddDoctorCard> createState() => _AddDoctorCardState();
}

class _AddDoctorCardState extends State<AddDoctorCard> {
  final formKey = GlobalKey<FormState>();
  final firstName = TextEditingController();
  final lastName = TextEditingController();
  final email = TextEditingController();
  final password = TextEditingController(text: generateTemporaryPassword());
  bool saving = false;
  Map<String, String> fieldErrors = const {};
  String? error;

  /// The account just created and the password it was given.
  ({AdminUser user, String password})? created;

  @override
  void dispose() {
    firstName.dispose();
    lastName.dispose();
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    setState(() {
      fieldErrors = const {};
      error = null;
    });
    if (!formKey.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      final user = await widget.store.createClinician(
        firstName: firstName.text,
        lastName: lastName.text,
        email: email.text,
        password: password.text,
      );
      if (!mounted) return;
      setState(() {
        created = (user: user, password: password.text);
        firstName.clear();
        lastName.clear();
        email.clear();
        password.text = generateTemporaryPassword();
      });
      widget.onCreated(user);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        fieldErrors = e.fieldErrors;
        error = e.fieldErrors.isEmpty ? e.message : null;
      });
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  String? required(String? value, String label) =>
      (value == null || value.trim().isEmpty) ? '$label is required' : null;

  Widget field(
    TextEditingController controller,
    String label,
    String key, {
    String? Function(String?)? validator,
    Widget? suffix,
  }) {
    return SizedBox(
      width: 240,
      child: TextFormField(
        controller: controller,
        enabled: !saving,
        validator: validator ?? (v) => required(v, label),
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          errorText: fieldErrors[key],
          errorMaxLines: 3,
          suffixIcon: suffix,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final done = created;
    return PanelCard(
      title: 'Add a doctor',
      child: Form(
        key: formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const MutedText(
                'The doctor signs in to this panel with the email and the '
                'temporary password below. Give the password to them in '
                'person or by phone, not by email.'),
            const SizedBox(height: 16),
            Wrap(
              spacing: 16,
              runSpacing: 12,
              children: [
                field(firstName, 'First name', 'firstName'),
                field(lastName, 'Last name', 'lastName'),
                field(email, 'Email', 'email', validator: (v) {
                  final empty = required(v, 'Email');
                  if (empty != null) return empty;
                  return v!.contains('@') ? null : 'Email format is invalid';
                }),
                field(
                  password,
                  'Temporary password',
                  'password',
                  validator: (v) => (v == null || v.length < 8)
                      ? 'Password must be at least 8 characters'
                      : null,
                  suffix: IconButton(
                    tooltip: 'New password',
                    onPressed: saving
                        ? null
                        : () => setState(
                            () => password.text = generateTemporaryPassword()),
                    icon: const Icon(Icons.autorenew_rounded, size: 20),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                FilledButton.icon(
                  onPressed: saving ? null : submit,
                  icon: saving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.person_add_alt_1_rounded),
                  label: const Text('Add doctor'),
                ),
                if (error != null) ...[
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(error!,
                        style: const TextStyle(color: DiaMateTheme.danger)),
                  ),
                ],
              ],
            ),
            if (done != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: DiaMateTheme.success.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle_rounded,
                        color: DiaMateTheme.success),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SelectableText(
                        'Account created for Dr. ${done.user.name} '
                        '(${done.user.email}). Temporary password: '
                        '${done.password}',
                      ),
                    ),
                    IconButton(
                      tooltip: 'Copy password',
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: done.password));
                        showPanelMessage(context, 'Password copied.');
                      },
                      icon: const Icon(Icons.copy_rounded, size: 20),
                    ),
                    IconButton(
                      tooltip: 'Hide',
                      onPressed: () => setState(() => created = null),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
