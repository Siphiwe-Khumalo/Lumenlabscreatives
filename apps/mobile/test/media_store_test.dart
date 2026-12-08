import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pingo/core/api_client.dart';
import 'package:pingo/core/attachment_cache.dart';
import 'package:pingo/core/media_store.dart';
import 'package:pingo/core/models.dart';
import 'package:pingo/core/session_store.dart';

class MemoryMediaStore extends MediaStore {
  final files = <String, Uint8List>{};
  @override
  Future<Uint8List?> read(String key) async => files[key];
  @override
  Future<void> write(String key, Uint8List bytes) async => files[key] = bytes;
  @override
  Future<String?> path(String key) async => files.containsKey(key) ? '/mem/$key' : null;
}

void main() {
  const id = '01900000-0000-7000-8000-000000000001';
  late List<String> requests;
  var serverHasIt = true;

  AttachmentCache make(MemoryMediaStore store) {
    final client = MockClient((req) async {
      requests.add(req.url.path);
      if (!serverHasIt) return http.Response('{"code":"not_found"}', 404);
      return http.Response.bytes(req.url.path.endsWith('/preview') ? [1] : [1, 2, 3], 200);
    });
    final api = ApiClient(baseUrl: 'http://api.test', store: MemorySessionStore(), httpClient: client);
    api.session = Session(accountId: 'a', deviceId: 'd', accessToken: 't', refreshToken: 'r');
    return AttachmentCache(api, store: store);
  }

  setUp(() {
    requests = [];
    serverHasIt = true;
  });

  test('downloads are kept on the device and used after the server erases them', () async {
    final store = MemoryMediaStore();
    expect(await make(store).get(id), [1, 2, 3]);
    expect(store.files[id], [1, 2, 3]);
    serverHasIt = false; // media retention erased the server copy
    requests.clear();
    expect(await make(store).get(id), [1, 2, 3]); // new session (app restart): from the device
    expect(requests, isEmpty);
    expect(await make(store).get(id, preview: true), [1, 2, 3]); // no preview saved → full copy
  });

  test('viewing a preview also saves the full media; own uploads are saved without download', () async {
    final store = MemoryMediaStore();
    final cache = make(store);
    expect(await cache.get(id, preview: true), [1]);
    await Future<void>.delayed(Duration.zero);
    await cache.save(id);
    expect(store.files[id], [1, 2, 3]);
    expect(store.files['$id.preview'], [1]);

    const mine = '01900000-0000-7000-8000-000000000002';
    requests.clear();
    cache.put(mine, Uint8List.fromList([9]));
    await Future<void>.delayed(Duration.zero);
    expect(store.files[mine], [9]);
    expect(requests, isEmpty);
  });
}
