import 'package:flutter/material.dart';

import 'models/user_role.dart';
import 'services/auth_service.dart';
import 'web/panel_app.dart';

/// Entry point of the doctor & admin web panel. The mobile app (patients and
/// caregivers) starts from lib/main.dart.
///
///   flutter run -d chrome -t lib/main_web.dart
///   flutter build web -t lib/main_web.dart --dart-define=API_BASE_URL=https://...
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  var user = await authService.restoreSession();
  // Only doctors and admins have a web panel.
  if (user != null && !user.role.usesWebPanel) {
    await authService.logout();
    user = null;
  }

  runApp(DiaMatePanelApp(initialUser: user));
}
