import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'app.dart';
import 'core/api_client.dart';
import 'core/session_store.dart';
import 'design_system/appearance.dart';
import 'design_system/theme.dart';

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

const _serverKey = 'pingo.server.v1';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (_e2e) SemanticsBinding.instance.ensureSemantics();
  var base = apiBaseUrl;
  if (_apiUrlDefine == 'ask') {
    // Builds for self-hosted launches: the server address is entered once (shown on the
    // download page) and remembered. It can be changed later by signing out.
    const store = FlutterSecureStorage();
    final saved = await store.read(key: _serverKey);
    if (saved == null) {
      runApp(ServerSetupApp(onDone: (url) async {
        await store.write(key: _serverKey, value: url);
        _start(url);
      }));
      return;
    }
    base = saved;
  }
  _start(base);
}

void _start(String base) {
  final api = ApiClient(baseUrl: base, store: SecureSessionStore(), platform: _platform());
  runApp(PingoApp(services: AppServices(api: api)));
}

/// First-launch screen for "ask" builds: enter the server address from the download page.
class ServerSetupApp extends StatefulWidget {
  const ServerSetupApp({super.key, required this.onDone});

  final Future<void> Function(String url) onDone;

  @override
  State<ServerSetupApp> createState() => _ServerSetupAppState();
}

class _ServerSetupAppState extends State<ServerSetupApp> {
  final _ctl = TextEditingController();
  String? _error;
  bool _busy = false;

  Future<void> _connect() async {
    var t = _ctl.text.trim();
    if (!t.contains('://')) t = 'https://$t';
    final u = Uri.tryParse(t);
    if (u == null || u.host.isEmpty || (u.scheme != 'https' && u.host != 'localhost' && u.host != '10.0.2.2')) {
      setState(() => _error = 'Enter the https:// address from the Pingo download page');
      return;
    }
    setState(() => (_busy = true, _error = null));
    final origin = u.origin;
    try {
      final res = await http.get(Uri.parse('$origin/healthz')).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200 || !res.body.contains('ok')) throw Exception();
      await widget.onDone(origin);
    } catch (_) {
      if (mounted) setState(() => (_busy = false, _error = 'Couldn’t reach a Pingo server at $origin'));
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Pingo',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light, accent: accentOptions.first, bubble: accentOptions.first),
        darkTheme: buildTheme(Brightness.dark, accent: accentOptions.first, bubble: accentOptions.first),
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(28), children: [
                  Image.asset('assets/branding/icon.png', width: 88, height: 88),
                  const SizedBox(height: 16),
                  const Text('Connect to Pingo', textAlign: TextAlign.center, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  const Text('Paste the server address shown on the page where you downloaded Pingo.', textAlign: TextAlign.center),
                  const SizedBox(height: 20),
                  TextField(
                    key: const Key('server.address'),
                    controller: _ctl,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: InputDecoration(labelText: 'Server address', hintText: 'https://…', errorText: _error),
                    onSubmitted: (_) => _connect(),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: _busy ? null : _connect, child: Text(_busy ? 'Connecting…' : 'Continue')),
                ]),
              ),
            ),
          ),
        ),
      );
}
