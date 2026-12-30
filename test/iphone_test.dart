import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/core/i18n.dart';
import 'package:safelens_mobile/core/server_address.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/features/auth/auth_controller.dart';
import 'package:safelens_mobile/features/auth/login_screen.dart';
import 'package:safelens_mobile/features/incidents/incidents_repository.dart';
import 'package:safelens_mobile/features/incidents/outbox.dart';

import 'accounts_test.dart' show FakeApi;

void main() {
  setUp(AppSettings.instance.reset);

  test('adresse du serveur : ce que l’on peut saisir', () {
    expect(ServerAddress.normalize('192.168.1.194'), 'http://192.168.1.194:3000');
    expect(ServerAddress.normalize(' http://192.168.1.194:3000/ '), 'http://192.168.1.194:3000');
    expect(ServerAddress.normalize('pc-rayen.local:4000'), 'http://pc-rayen.local:4000');
    expect(ServerAddress.normalize('https://safelens.etap.com.tn'), 'https://safelens.etap.com.tn');
    for (final bad in ['', '192.168.1 194', 'ftp://192.168.1.1', 'http://', 'javascript:alert(1)']) {
      expect(ServerAddress.normalize(bad), isNull, reason: bad);
    }
  });

  test('recherche : le même réseau, les adresses les plus proches d’abord', () async {
    final near = ServerAddress.sameNetwork('192.168.1.190');
    expect(near, hasLength(253));
    expect(near.take(2), containsAll(['192.168.1.189', '192.168.1.191']));
    expect(near, isNot(contains('192.168.1.190')));
    expect(['192.168.1.4', '10.0.0.3', '172.20.10.2'].every(ServerAddress.isPrivate), isTrue); // Wi-Fi, box, partage de connexion
    expect(['8.8.8.8', '172.40.1.1', '100.64.0.1'].any(ServerAddress.isPrivate), isFalse);

    final asked = <String>[];
    final server = ServerAddress(neighbours: () async => near, probe: (u) async {
      asked.add(u);
      return u == 'http://192.168.1.194:3000';
    });
    expect(await server.search(), 'http://192.168.1.194:3000');
    expect(asked, hasLength(32)); // s'arrête au premier groupe
    expect(await ServerAddress(neighbours: () async => near, probe: (_) async => false).search(), isNull);
  });

  testWidgets('iPhone : le premier lancement demande le serveur et n’enregistre qu’une adresse qui répond', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    TestWidgetsFlutterBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'), (_) async => null);
    t.view
      ..physicalSize = const Size(393 * 2, 1400 * 2)
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    Future<void> wait([int ms = 900]) async {
      for (var i = 0; i < ms ~/ 100; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    final api = FakeApi();
    final server = ServerAddress(probe: (u) async => u == 'http://192.168.1.194:3000', neighbours: () async => const []);
    await t.pumpWidget(MaterialApp(theme: SafeLensTheme.light, home: LoginScreen(auth: AuthController(api), server: server)));
    await wait();
    expect(find.byKey(const Key('address')), findsOneWidget);
    await t.tap(find.byKey(const Key('search-server')));
    await wait();
    expect(find.textContaining('Aucun serveur trouvé'), findsOneWidget);
    await t.enterText(find.byKey(const Key('address')), '192.168.1.7');
    await t.tap(find.byKey(const Key('save-server')));
    await wait();
    expect(find.text('DerrickSafe ne répond pas à cette adresse.'), findsOneWidget);
    expect(api.dio.options.baseUrl, contains('10.0.2.2'));
    await t.enterText(find.byKey(const Key('address')), '192.168.1.194');
    await t.tap(find.byKey(const Key('save-server')));
    await wait();
    expect(find.text('Serveur : 192.168.1.194:3000'), findsOneWidget);
    expect(api.dio.options.baseUrl, 'http://192.168.1.194:3000');
    debugDefaultTargetPlatformOverride = null;
  });

  test('après une mise à jour, l’iPhone retrouve les photos des rapports hors ligne', () async {
    final root = Directory.systemTemp.createTempSync('safelens-iphone');
    addTearDown(() => root.deleteSync(recursive: true));
    final before = Directory('${root.path}/ancien')..createSync();
    final photo = File('${root.path}/photo.jpg')..writeAsBytesSync([1, 2, 3]);
    final repository = IncidentsRepository(FakeApi());
    final d = IncidentDraft(clientUuid: 'u-1')
      ..title = 'Fuite'
      ..photoPaths.add(photo.path);
    d.uploaded[photo.path] = 'm1';
    await Outbox(repository, baseDir: () async => before).add(d);

    final after = Directory('${root.path}/nouveau');
    before.renameSync(after.path);
    final again = Outbox(repository, baseDir: () async => after);
    await again.load();
    final back = again.entries.single.draft;
    expect(File(back.photoPaths.single).existsSync(), isTrue);
    expect(back.uploaded, {back.photoPaths.single: 'm1'}); // pas renvoyée une seconde fois
  });
}
