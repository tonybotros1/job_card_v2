import 'package:flutter/foundation.dart';

/// Build-time settings.
class AppConfig {
  AppConfig._();

  /// Shown at the bottom of the portal's menu and on the phone's sign-in page,
  /// so a stale copy is easy to spot. Bump it with every release.
  static const build = '5 Dec 2026 · 8';

  /// The buttons that read the plate, mileage and chassis number from a photo.
  /// Hidden for now (Tony, 5 Dec 2026); everything behind them is kept, so
  /// setting this to true brings them back.
  static const photoReading = false;

  static const _production = 'https://jobcard.example.com/jobcard/api';

  /// Set with `--dart-define=API_BASE=http://localhost:8787/api` for local work.
  static const _fromBuild = String.fromEnvironment('API_BASE');

  /// Address of the API, without a trailing slash.
  static String get apiBase {
    if (_fromBuild.isNotEmpty) return _fromBuild;
    // The portal is served from the same address as its API.
    if (kIsWeb) return '${Uri.base.origin}/jobcard/api';
    return _production;
  }
}
