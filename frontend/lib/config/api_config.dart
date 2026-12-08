import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';

class ApiConfig {
  ApiConfig._();

  static const String _override =
      String.fromEnvironment('API_BASE_URL');

  /// The web panel served by Nginx under /panel calls the API on the
  /// address it was loaded from (same origin, so no CORS):
  ///   flutter build web --dart-define=API_SAME_ORIGIN=true
  static const bool _sameOrigin = bool.fromEnvironment('API_SAME_ORIGIN');

  static String get baseUrl {
    if (_override.isNotEmpty) {
      return _override;
    }

    if (kIsWeb) {
      return webBaseUrl(sameOrigin: _sameOrigin, pageOrigin: Uri.base.origin);
    }

    if (Platform.isAndroid) {
      return 'http://10.0.2.2:8080';
    }

    return 'http://localhost:8080';
  }

  static const String apiPrefix = '/api/v1';

  static const Duration timeout = Duration(seconds: 15);

  /// For file uploads (voice message, meal photo). The backend waits up to
  /// 60 s for speech recognition (ai.voice-read-timeout) and 30 s for the
  /// photo model, and the first voice message after a restart also loads the
  /// Whisper model, so [timeout] would give up while the answer is still on
  /// its way and hide the real result ("no speech detected", the foods...).
  static const Duration uploadTimeout = Duration(seconds: 90);

  /// [pageOrigin] is e.g. https://diamate.example:8443 for a page loaded
  /// from https://diamate.example:8443/panel/. Without [sameOrigin] the
  /// panel talks to a backend run from the IDE.
  static String webBaseUrl({required bool sameOrigin, required String pageOrigin}) =>
      sameOrigin ? pageOrigin : 'http://localhost:8080';
}
