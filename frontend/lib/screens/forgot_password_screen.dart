import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/api_exception.dart';
import '../services/auth_service.dart';

/// "Forgot password?": first the email, then the 6-digit code from the email
/// with a new password. Pops with the email once the password was changed.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.email = '', this.auth});

  /// What was typed on the login screen.
  final String email;

  /// Defaults to [authService]; tests pass their own.
  final AuthService? auth;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  static const _blue = Color(0xFF168AF7);
  static const _muted = Color(0xFF718096);
  static const _background = Color(0xFFF7FAFD);

  late final AuthService _auth = widget.auth ?? authService;

  late final _emailController = TextEditingController(text: widget.email);
  final _codeController = TextEditingController();
  final _newController = TextEditingController();
  final _confirmController = TextEditingController();

  /// Second step: the code and the new password.
  bool _enterCode = false;
  bool _showPasswords = false;
  bool _busy = false;
  Map<String, String> _errors = {};

  @override
  void dispose() {
    _emailController.dispose();
    _codeController.dispose();
    _newController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  String get _email => _emailController.text.trim();

  bool _checkEmail() {
    final valid = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email);
    setState(() => _errors = {
          if (!valid) 'email': 'Enter a valid email address.',
        });
    return valid;
  }

  Future<void> _sendCode() async {
    if (!_checkEmail()) {
      return;
    }
    if (await _run(() => _auth.requestPasswordReset(_email))) {
      setState(() => _enterCode = true);
      _showMessage(
        'If this email has a DiaMate account, a code is on its way.',
      );
    }
  }

  /// For someone who left the app to read the email and had to start again.
  void _haveCode() {
    if (_checkEmail()) {
      setState(() => _enterCode = true);
    }
  }

  Future<void> _reset() async {
    final code = _codeController.text.trim();
    final next = _newController.text;

    final errors = <String, String>{
      if (code.length != 6) 'code': 'Enter the 6-digit code from the email.',
      if (next.length < 8)
        'newPassword': 'Password must be at least 8 characters.'
      else if (utf8.encode(next).length > 72)
        'newPassword': 'Password is too long.',
      if (_confirmController.text != next) 'confirm': 'Passwords do not match.',
    };
    setState(() => _errors = errors);
    if (errors.isNotEmpty) {
      return;
    }

    final email = _email;
    if (await _run(() => _auth.resetPassword(
          email: email,
          code: code,
          newPassword: next,
        ))) {
      if (mounted) {
        Navigator.pop(context, email);
      }
    }
  }

  /// Runs a request with the button disabled; false (and the error on the
  /// screen) when it failed.
  Future<bool> _run(Future<void> Function() request) async {
    setState(() => _busy = true);
    try {
      await request();
      return mounted;
    } on ApiException catch (e) {
      if (!mounted) {
        return false;
      }
      setState(() => _errors = e.fieldErrors);
      if (e.fieldErrors.isEmpty) {
        _showMessage(e.message);
      }
      return false;
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
        title: const Text('Reset password'),
        backgroundColor: _background,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: const Color(0xFFE7EDF3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _enterCode ? _buildCodeStep() : _buildEmailStep(),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildEmailStep() {
    return [
      const Text(
        'Enter the email of your account. We will send you a 6-digit code to '
        'set a new password.',
        style: TextStyle(fontSize: 14, height: 1.5, color: _muted),
      ),
      const SizedBox(height: 18),
      TextField(
        key: const ValueKey('reset_email'),
        controller: _emailController,
        keyboardType: TextInputType.emailAddress,
        autocorrect: false,
        enableSuggestions: false,
        decoration: _decoration('Email', Icons.email_outlined, 'email'),
      ),
      const SizedBox(height: 18),
      _button('Send code', _sendCode),
      const SizedBox(height: 6),
      TextButton(
        onPressed: _busy ? null : _haveCode,
        child: const Text('I already have a code'),
      ),
    ];
  }

  List<Widget> _buildCodeStep() {
    return [
      Text(
        'Enter the code sent to $_email. It works for 15 minutes. If you do '
        'not see the email, check your spam folder.',
        style: const TextStyle(fontSize: 14, height: 1.5, color: _muted),
      ),
      const SizedBox(height: 18),
      TextField(
        key: const ValueKey('reset_code'),
        controller: _codeController,
        keyboardType: TextInputType.number,
        autofillHints: const [AutofillHints.oneTimeCode],
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(6),
        ],
        decoration: _decoration('6-digit code', Icons.pin_outlined, 'code'),
      ),
      const SizedBox(height: 14),
      _passwordField('New password', _newController, 'newPassword',
          helper: 'At least 8 characters'),
      const SizedBox(height: 14),
      _passwordField('Confirm new password', _confirmController, 'confirm'),
      const SizedBox(height: 18),
      _button('Save new password', _reset),
      const SizedBox(height: 6),
      TextButton(
        onPressed: _busy
            ? null
            : () => setState(() {
                  _enterCode = false;
                  _codeController.clear();
                  _errors = {};
                }),
        child: const Text('Send a new code or change the email'),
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
      key: ValueKey('reset_$errorKey'),
      controller: controller,
      obscureText: !_showPasswords,
      autocorrect: false,
      enableSuggestions: false,
      decoration: _decoration(label, Icons.lock_outline_rounded, errorKey)
          .copyWith(
        helperText: helper,
        suffixIcon: IconButton(
          tooltip: _showPasswords ? 'Hide passwords' : 'Show passwords',
          onPressed: () => setState(() => _showPasswords = !_showPasswords),
          icon: Icon(
            _showPasswords
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
          ),
        ),
      ),
    );
  }

  InputDecoration _decoration(String label, IconData icon, String errorKey) {
    return InputDecoration(
      labelText: label,
      errorText: _errors[errorKey],
      errorMaxLines: 2,
      prefixIcon: Icon(icon),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
    );
  }

  Widget _button(String label, VoidCallback onPressed) {
    return SizedBox(
      height: 52,
      child: FilledButton(
        onPressed: _busy ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: _blue,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(17),
          ),
        ),
        child: _busy
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: Colors.white,
                ),
              )
            : Text(
                label,
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
      ),
    );
  }
}
