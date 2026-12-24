import 'dart:convert';

import 'package:flutter/material.dart';

import '../models/user_role.dart';
import '../services/api_exception.dart';
import '../services/auth_service.dart';

/// Profile & Settings, for patients and caregivers: the account's own details
/// (GET /users/me) and a form to change the password (POST /auth/password).
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, this.auth});

  /// Defaults to [authService]; tests pass their own.
  final AuthService? auth;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  static const _blue = Color(0xFF168AF7);
  static const _muted = Color(0xFF718096);
  static const _background = Color(0xFFF7FAFD);

  late final AuthService _auth = widget.auth ?? authService;

  Map<String, dynamic>? _profile;
  String? _profileError;

  final _currentController = TextEditingController();
  final _newController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _showPasswords = false;
  bool _saving = false;
  Map<String, String> _errors = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _currentController.dispose();
    _newController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final profile = await _auth.loadProfile();
      if (mounted) {
        setState(() {
          _profile = profile;
          _profileError = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _profileError = e.message);
      }
    }
  }

  Future<void> _changePassword() async {
    final current = _currentController.text;
    final next = _newController.text;

    final errors = <String, String>{
      if (current.isEmpty) 'currentPassword': 'Enter your current password.',
      if (next.length < 8)
        'newPassword': 'Password must be at least 8 characters.'
      else if (utf8.encode(next).length > 72)
        'newPassword': 'Password is too long.'
      else if (next == current)
        'newPassword': 'Choose a password different from the current one.',
      if (_confirmController.text != next) 'confirm': 'Passwords do not match.',
    };

    setState(() => _errors = errors);
    if (errors.isNotEmpty) {
      return;
    }

    setState(() => _saving = true);

    try {
      await _auth.changePassword(currentPassword: current, newPassword: next);
    } on ApiException catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _saving = false;
        _errors = e.fieldErrors;
      });
      if (e.fieldErrors.isEmpty) {
        _showMessage(e.message);
      }
      return;
    }

    if (!mounted) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = false;
      _currentController.clear();
      _newController.clear();
      _confirmController.clear();
    });
    _showMessage('Password changed. Other devices were signed out.');
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
        title: const Text('Profile & Settings'),
        backgroundColor: _background,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _card(_buildDetails()),
              const SizedBox(height: 18),
              _card(_buildPasswordForm()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card(List<Widget> children) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE7EDF3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  List<Widget> _buildDetails() {
    // Name, email and role are known from the login, also while offline.
    final user = _auth.currentUser;
    final profile = _profile;

    return [
      const Text(
        'My details',
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 10),
      if (user != null) ...[
        _detail('Name', user.fullName),
        _detail('Email', user.email),
        _detail(
          'Account type',
          user.role == UserRole.caregiver ? 'Caregiver' : 'Patient',
        ),
      ],
      if (profile != null) ...[
        _detail('Date of birth', _date(profile['dateOfBirth'])),
        _detail('Gender', _gender(profile['gender'])),
      ] else if (_profileError != null)
        Row(
          children: [
            Expanded(
              child: Text(
                _profileError!,
                style: const TextStyle(fontSize: 12, color: _muted),
              ),
            ),
            TextButton(onPressed: _load, child: const Text('Retry')),
          ],
        )
      else
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: LinearProgressIndicator(minHeight: 2),
        ),
    ];
  }

  Widget _detail(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, color: _muted),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  /// "1990-05-14" -> "14/05/1990"
  static String _date(Object? value) {
    final parts = '${value ?? ''}'.split('-');
    return parts.length == 3 ? parts.reversed.join('/') : 'Not set';
  }

  static String _gender(Object? value) => switch (value) {
        'FEMALE' => 'Female',
        'MALE' => 'Male',
        'OTHER' => 'Other',
        _ => 'Not set',
      };

  List<Widget> _buildPasswordForm() {
    return [
      Row(
        children: [
          const Expanded(
            child: Text(
              'Change password',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
          IconButton(
            tooltip: _showPasswords ? 'Hide passwords' : 'Show passwords',
            onPressed: () => setState(() => _showPasswords = !_showPasswords),
            icon: Icon(
              _showPasswords
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      _passwordField('Current password', _currentController, 'currentPassword'),
      const SizedBox(height: 14),
      _passwordField(
        'New password',
        _newController,
        'newPassword',
        helper: 'At least 8 characters',
      ),
      const SizedBox(height: 14),
      _passwordField('Confirm new password', _confirmController, 'confirm'),
      const SizedBox(height: 18),
      SizedBox(
        height: 52,
        child: FilledButton(
          onPressed: _saving ? null : _changePassword,
          style: FilledButton.styleFrom(
            backgroundColor: _blue,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(17),
            ),
          ),
          child: _saving
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Colors.white,
                  ),
                )
              : const Text(
                  'Save new password',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
        ),
      ),
    ];
  }

  Widget _passwordField(
    String label,
    TextEditingController controller,
    String errorKey, {
    String? helper,
  }) {
    return TextField(
      controller: controller,
      obscureText: !_showPasswords,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        errorText: _errors[errorKey],
        errorMaxLines: 2,
        prefixIcon: const Icon(Icons.lock_outline_rounded),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }
}
