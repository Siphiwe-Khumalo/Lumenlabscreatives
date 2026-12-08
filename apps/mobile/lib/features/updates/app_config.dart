import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/api_client.dart';

/// Flags the installed app understands, with safe offline defaults (used before the first
/// fetch and when the server is unreachable). Unfinished features default to off.
const defaultFlags = <String, bool>{
  'pingo_ai': false,
  'communities': true,
  'calls': true,
  'studio': true,
  'sticker_creation': true,
  'gif_creation': true,
  'customisation': true,
  'experimental': false,
};

class AppRelease {
  AppRelease(this.j);

  final Map<String, dynamic> j;
  String get version => j['version'] as String;
  int get build => (j['build'] as num).toInt();
  String get notes => (j['notes'] as String?) ?? '';
  String get url => j['url'] as String;
  String? get sha256 => j['sha256'] as String?;
  int? get size => (j['size_bytes'] as num?)?.toInt();
}

class UpdateInfo {
  UpdateInfo({required this.latest, required this.mandatory, required this.history});

  final AppRelease latest;
  final bool mandatory;
  final List<AppRelease> history;
}

/// Remote feature flags (cached) and update checks, at launch and every 30 minutes.
class AppConfigController extends ChangeNotifier {
  AppConfigController(this.api, {FlutterSecureStorage? storage, this.platformOverride, this.buildOverride})
      : _store = storage ?? const FlutterSecureStorage();

  final ApiClient api;
  final FlutterSecureStorage _store;
  final String? platformOverride; // tests
  final int? buildOverride;
  static const _key = 'pingo.flags.v1';

  Map<String, bool> flags = Map.of(defaultFlags);
  UpdateInfo? update;
  String version = '';
  int build = 0;
  bool dismissedOptional = false;
  Timer? _timer;

  String get platform => platformOverride ??
      (kIsWeb
          ? 'web'
          : switch (defaultTargetPlatform) {
              TargetPlatform.android => 'android',
              TargetPlatform.iOS => 'ios',
              _ => 'web',
            });

  bool on(String key) => flags[key] ?? defaultFlags[key] ?? false;

  Future<void> init() async {
    if (buildOverride != null) {
      build = buildOverride!;
    } else {
      try {
        final info = await PackageInfo.fromPlatform();
        version = info.version;
        build = int.tryParse(info.buildNumber) ?? 0;
      } catch (_) {}
    }
    try {
      final raw = await _store.read(key: _key);
      if (raw != null) {
        final cached = (jsonDecode(raw) as Map).cast<String, dynamic>();
        for (final e in cached.entries) {
          if (defaultFlags.containsKey(e.key) && e.value is bool) flags[e.key] = e.value as bool;
        }
        notifyListeners();
      }
    } catch (_) {/* corrupt cache: keep defaults */}
    await checkUpdate();
    _timer ??= Timer.periodic(const Duration(minutes: 30), (_) => refresh());
  }

  Future<void> refresh() async {
    await Future.wait([checkUpdate(), loadFlags()]);
  }

  Future<void> loadFlags() async {
    if (api.session == null) return;
    try {
      final r = await api.appConfig(platform, build);
      final f = (r['flags'] as Map).cast<String, dynamic>();
      // Only keys this build knows about; unknown keys are ignored.
      for (final k in defaultFlags.keys) {
        if (f[k] is bool) flags[k] = f[k] as bool;
      }
      await _store.write(key: _key, value: jsonEncode(flags));
      notifyListeners();
    } catch (_) {/* offline: cached/default flags stay */}
  }

  Future<void> checkUpdate() async {
    if (platform == 'web') return; // the web app is always the deployed version
    try {
      final r = await api.appUpdate(platform, build);
      if (r['update_available'] == true && r['latest'] != null) {
        update = UpdateInfo(
          latest: AppRelease((r['latest'] as Map).cast<String, dynamic>()),
          mandatory: r['mandatory'] == true,
          history: [for (final h in (r['history'] as List? ?? const [])) AppRelease((h as Map).cast<String, dynamic>())],
        );
      } else {
        update = null;
      }
      notifyListeners();
    } catch (_) {}
  }

  void dismiss() {
    dismissedOptional = true;
    updateOpen = false;
    notifyListeners();
  }

  /// The update pop-up is showing its download/install panel.
  bool updateOpen = false;

  void openUpdate() {
    updateOpen = true;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
