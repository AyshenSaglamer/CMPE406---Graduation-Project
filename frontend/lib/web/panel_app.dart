import 'package:flutter/material.dart';

import '../models/app_user.dart';
import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';
import 'panel_login_screen.dart';
import 'panel_shell.dart';

/// The doctor & admin web panel (entry point: lib/main_web.dart). Shows the
/// sign-in card until a doctor or admin signs in, then their panel.
class DiaMatePanelApp extends StatefulWidget {
  const DiaMatePanelApp({super.key, this.initialUser, this.auth});

  /// A saved session restored at start-up (already checked to be a doctor or
  /// admin), or null.
  final AppUser? initialUser;

  /// Defaults to the app's [authService]; tests pass their own.
  final AuthService? auth;

  @override
  State<DiaMatePanelApp> createState() => _DiaMatePanelAppState();
}

class _DiaMatePanelAppState extends State<DiaMatePanelApp> {
  late AppUser? user = widget.initialUser;

  AuthService get auth => widget.auth ?? authService;

  @override
  void initState() {
    super.initState();
    // The session ended on the backend (token expired and could not be
    // refreshed): back to the sign-in card.
    ApiClient.onUnauthorized = () {
      if (mounted) setState(() => user = null);
    };
  }

  Future<void> signOut() async {
    await auth.logout();
    if (mounted) setState(() => user = null);
  }

  @override
  Widget build(BuildContext context) {
    final current = user;

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'DiaMate Panel',
      theme: DiaMateTheme.lightTheme,
      home: current == null
          ? PanelLoginScreen(
              auth: widget.auth,
              onSignedIn: (signedIn) => setState(() => user = signedIn),
            )
          : PanelShell(
              // A new shell for each account: the menu starts at the top.
              key: ValueKey(current.id),
              user: current,
              onSignOut: signOut,
            ),
    );
  }
}
