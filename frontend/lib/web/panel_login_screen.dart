import 'package:flutter/material.dart';

import '../models/app_user.dart';
import '../models/user_role.dart';
import '../services/api_exception.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';

/// Sign-in of the web panel. Only doctor and admin accounts get in; a patient
/// or caregiver is signed out again and pointed to the mobile app.
class PanelLoginScreen extends StatefulWidget {
  const PanelLoginScreen({super.key, required this.onSignedIn, this.auth});

  final ValueChanged<AppUser> onSignedIn;

  /// Defaults to the app's [authService]; tests pass their own.
  final AuthService? auth;

  @override
  State<PanelLoginScreen> createState() => _PanelLoginScreenState();
}

class _PanelLoginScreenState extends State<PanelLoginScreen> {
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  bool obscurePassword = true;
  bool isLoading = false;
  String? error;

  AuthService get auth => widget.auth ?? authService;

  Future<void> signIn() async {
    final email = emailController.text.trim();
    // Do not trim the password: spaces can be part of it.
    final password = passwordController.text;
    if (email.isEmpty || password.isEmpty) {
      setState(() => error = 'Please enter your email and password.');
      return;
    }

    setState(() {
      isLoading = true;
      error = null;
    });
    try {
      final user = await auth.login(email: email, password: password);
      if (!user.role.usesWebPanel) {
        await auth.logout();
        if (!mounted) return;
        setState(() => error = 'This panel is for doctors and admins. '
            'Patients and caregivers use the DiaMate mobile app.');
        return;
      }
      if (!mounted) return;
      widget.onSignedIn(user);
    } on ApiException catch (e) {
      if (!mounted) return;
      // 401: same text for an unknown email and a wrong password.
      setState(() => error = e.statusCode == 401
          ? 'Incorrect email or password.'
          : e.message);
    } finally {
      if (mounted) {
        setState(() => isLoading = false);
      }
    }
  }

  @override
  void dispose() {
    emailController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Container(
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0xFFE4ECF5)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x0F172033),
                    blurRadius: 24,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const PanelLogo(subtitle: 'Doctor & admin panel', size: 64),
                    const SizedBox(height: 28),
                    TextField(
                      controller: emailController,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Email',
                        prefixIcon: Icon(Icons.mail_outline_rounded),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: passwordController,
                      obscureText: obscurePassword,
                      autofillHints: const [AutofillHints.password],
                      onSubmitted: (_) => isLoading ? null : signIn(),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock_outline_rounded),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          tooltip:
                              obscurePassword ? 'Show password' : 'Hide password',
                          icon: Icon(obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined),
                          onPressed: () => setState(
                              () => obscurePassword = !obscurePassword),
                        ),
                      ),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 14),
                      Text(
                        error!,
                        style: const TextStyle(
                          color: DiaMateTheme.danger,
                          fontSize: 13,
                        ),
                      ),
                    ],
                    const SizedBox(height: 22),
                    SizedBox(
                      height: 48,
                      child: ElevatedButton(
                        onPressed: isLoading ? null : signIn,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: DiaMateTheme.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: isLoading
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('Sign in'),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Doctor accounts are created by an admin.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: DiaMateTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The DiaMate mark with a line under the name; on the sign-in card and at the
/// top of the side menu.
class PanelLogo extends StatelessWidget {
  const PanelLogo({super.key, required this.subtitle, this.size = 48});

  final String subtitle;

  /// The logo's width and height.
  final double size;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // The app's own logo (the smiling drop with the heart), as on the
        // phone's home screen.
        ClipRRect(
          borderRadius: BorderRadius.circular(size * 0.25),
          child: Image.asset(
            'assets/icon/app_logo_256.png',
            width: size,
            height: size,
            semanticLabel: 'DiaMate logo',
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'DiaMate',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: DiaMateTheme.textPrimary,
                ),
              ),
              Text(
                subtitle,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  color: DiaMateTheme.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
