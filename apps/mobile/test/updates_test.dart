import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pingo/core/api_client.dart';
import 'package:pingo/core/models.dart';
import 'package:pingo/core/session_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pingo/design_system/theme.dart';
import 'package:pingo/features/updates/app_config.dart';
import 'package:pingo/features/updates/update_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FlutterSecureStorage.setMockInitialValues({});

  late Map<String, dynamic> updateResponse;
  late Map<String, dynamic> flagsResponse;
  var offline = false;

  ApiClient api() {
    final client = MockClient((req) async {
      if (offline) throw http.ClientException('offline');
      if (req.url.path == '/v1/app/update') {
        expect(req.url.queryParameters['platform'], 'android');
        return http.Response(jsonEncode(updateResponse), 200, headers: {'content-type': 'application/json'});
      }
      if (req.url.path == '/v1/app/config') return http.Response(jsonEncode(flagsResponse), 200, headers: {'content-type': 'application/json'});
      return http.Response('{}', 404);
    });
    final a = ApiClient(baseUrl: 'http://api.test', store: MemorySessionStore(), httpClient: client);
    a.session = Session(accountId: 'a', deviceId: 'd', accessToken: 't', refreshToken: 'r');
    return a;
  }

  Map<String, dynamic> rel(String v, int b, {bool mandatory = false}) =>
      {'version': v, 'build': b, 'notes': 'Notes $v', 'url': 'https://dl.example/p.apk', 'sha256': 'ab' * 32, 'mandatory': mandatory};

  setUp(() {
    offline = false;
    updateResponse = {'update_available': false, 'history': []};
    flagsResponse = {'flags': {}};
  });

  test('optional and mandatory updates are detected with release notes', () async {
    updateResponse = {'update_available': true, 'mandatory': false, 'latest': rel('1.2.0', 3), 'history': [rel('1.2.0', 3), rel('1.1.0', 2)]};
    final c = AppConfigController(api(), platformOverride: 'android', buildOverride: 1);
    await c.init();
    expect(c.update!.latest.version, '1.2.0');
    expect(c.update!.mandatory, isFalse);
    expect(c.update!.history.map((r) => r.notes), ['Notes 1.2.0', 'Notes 1.1.0']);
    updateResponse = {...updateResponse, 'mandatory': true};
    await c.checkUpdate();
    expect(c.update!.mandatory, isTrue);
    updateResponse = {'update_available': false, 'history': []};
    await c.checkUpdate();
    expect(c.update, isNull);
    c.dispose();
  });

  test('flags: remote values, unknown keys ignored, cached for offline use, safe defaults', () async {
    final c = AppConfigController(api(), platformOverride: 'android', buildOverride: 1);
    expect(c.on('pingo_ai'), isFalse); // unfinished features default off
    expect(c.on('calls'), isTrue);
    flagsResponse = {'flags': {'calls': false, 'pingo_ai': true, 'not_in_this_build': true}};
    await c.loadFlags();
    expect(c.on('calls'), isFalse);
    expect(c.on('pingo_ai'), isTrue);
    expect(c.flags.containsKey('not_in_this_build'), isFalse);
    c.dispose();

    // Next launch while offline: cached flags apply.
    offline = true;
    final c2 = AppConfigController(api(), platformOverride: 'android', buildOverride: 1);
    await c2.init();
    expect(c2.on('calls'), isFalse);
    await c2.loadFlags(); // fails quietly
    expect(c2.on('calls'), isFalse);
    c2.dispose();
  });

  testWidgets('update pop-up: shows on launch, Update now opens the install panel, Later hides it', (tester) async {
    updateResponse = {'update_available': true, 'mandatory': false, 'latest': rel('1.4.0', 8), 'history': [rel('1.4.0', 8)]};
    final c = AppConfigController(api(), platformOverride: 'android', buildOverride: 7);
    await tester.runAsync(c.checkUpdate);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: const Scaffold(body: Text('home')),
      builder: (context, child) => Stack(children: [child!, Positioned.fill(child: UpdateGate(config: c))]), // above the navigator, as in the app
    ));
    expect(find.text('Update available'), findsOneWidget);
    await tester.tap(find.byKey(const Key('update.view')));
    await tester.pump();
    expect(find.byKey(const Key('update.install')), findsOneWidget);
    await tester.tap(find.text('Later'));
    await tester.pump();
    expect(find.text('Update available'), findsNothing);
    expect(find.byKey(const Key('update.install')), findsNothing);
    c.dispose();
  });
}
