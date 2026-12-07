import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/api_client.dart';
import 'core/session_store.dart';

/// Builds used by browser end-to-end tests enable the semantics tree so tests can address
/// widgets by accessible role and label (also how screen readers see the app).
const _e2e = bool.fromEnvironment('PINGO_E2E');

/// API base URL, set at build time: --dart-define=PINGO_API_URL=https://api.example.com
/// (Android emulator → http://10.0.2.2:8080 for a server on the host machine.)
const _apiUrlDefine = String.fromEnvironment('PINGO_API_URL', defaultValue: 'http://localhost:8080');

/// Build with --dart-define=PINGO_API_URL=same-origin when the server also serves the web app
/// (one link for app + API); otherwise the given URL.
String get apiBaseUrl => _apiUrlDefine == 'same-origin' ? Uri.base.origin : _apiUrlDefine;

String _platform() {
  if (kIsWeb) return 'web';
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => 'android',
    TargetPlatform.iOS => 'ios',
    TargetPlatform.macOS || TargetPlatform.windows || TargetPlatform.linux => 'desktop',
    _ => 'unknown',
  };
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (_e2e) SemanticsBinding.instance.ensureSemantics();
  final api = ApiClient(baseUrl: apiBaseUrl, store: SecureSessionStore(), platform: _platform());
  runApp(PingoApp(services: AppServices(api: api)));
}
