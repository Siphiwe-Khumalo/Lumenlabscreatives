import 'app_config.dart';

/// Web: nothing to install (the site is always current).
Future<String?> installUpdate(AppRelease r, void Function(double progress) onProgress) async => 'Reload the page to get the latest version.';
