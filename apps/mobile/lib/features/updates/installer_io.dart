import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_config.dart';

/// Android: downloads the APK over HTTPS, verifies its SHA-256 against the release record,
/// then hands it to the system installer (the user confirms; Android only installs it over the
/// existing app if it is signed with the same key, so data is kept).
/// iOS: opens the TestFlight / App Store / ad-hoc install page — apps can't replace themselves.
/// Returns an error message, or null on success.
Future<String?> installUpdate(AppRelease r, void Function(double progress) onProgress) async {
  final uri = Uri.parse(r.url);
  if (Platform.isIOS || !r.url.toLowerCase().contains('.apk')) {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    return ok ? null : 'Couldn’t open the update page.';
  }
  if (!Platform.isAndroid) return 'Updates are installed from the download page on this device.';
  if (uri.scheme != 'https') return 'Insecure download refused.';
  final expected = r.sha256?.toLowerCase();
  if (expected == null || expected.length != 64) return 'This release has no checksum; download refused.';
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/pingo-${r.version}-${r.build}.apk');
  final client = http.Client();
  try {
    final res = await client.send(http.Request('GET', uri));
    if (res.statusCode != 200) return 'Download failed (${res.statusCode}).';
    final total = res.contentLength ?? r.size ?? 0;
    final sink = file.openWrite();
    var got = 0;
    final hashSink = _Sink();
    final hasher = sha256.startChunkedConversion(hashSink);
    await for (final chunk in res.stream) {
      sink.add(chunk);
      hasher.add(chunk);
      got += chunk.length;
      if (total > 0) onProgress(got / total);
    }
    await sink.close();
    hasher.close();
    if (hashSink.value.toString() != expected) {
      await file.delete();
      return 'The download didn’t match the published checksum and was deleted.';
    }
    final result = await OpenFilex.open(file.path, type: 'application/vnd.android.package-archive');
    if (result.type != ResultType.done) {
      return 'Allow “Install unknown apps” for Pingo in Android settings, then try again.';
    }
    return null;
  } catch (_) {
    return 'Download failed. Check your connection and try again.';
  } finally {
    client.close();
  }
}

class _Sink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}
