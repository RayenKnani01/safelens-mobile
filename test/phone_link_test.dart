import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/core/api_client.dart';
import 'package:safelens_mobile/core/i18n.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/features/auth/auth_controller.dart';
import 'package:safelens_mobile/features/emergency/emergency_screen.dart';
import 'package:safelens_mobile/features/home/home_screen.dart';
import 'package:safelens_mobile/features/incidents/incident.dart';
import 'package:safelens_mobile/features/incidents/incidents_repository.dart';
import 'package:safelens_mobile/features/notifications/notifications_screen.dart';
import 'package:safelens_mobile/features/notifications/phone_alerts.dart';
import 'package:safelens_mobile/features/notifications/phone_link.dart';

import 'accounts_test.dart' show MemoryStorage;
import 'emergency_test.dart' show EmergencyApi, emergencyJson, person;

Map<String, dynamic> phoneJson(String id, String name, {bool gone = false}) => {'id': id, 'name': name, 'linkedAt': '2026-12-29T19:00:00.000Z', 'gone': gone};
Map<String, dynamic> phoneState([List<Map<String, dynamic>> devices = const []]) =>
    {'available': true, 'enabled': devices.any((d) => d['gone'] != true), 'page': 'https://exemple.tn/alertes/', 'key': 'BCle', 'devices': devices};

const subscription = {
  'endpoint': 'https://web.push.apple.com/QAbc',
  'keys': {'p256dh': 'BP', 'auth': 'AU'},
};

/// Ce que la page « Alertes » écrit : base64url, sans « = ».
String linkOf(Object value) => 'safelens://push?d=${base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '')}';

class LinkApi extends EmergencyApi {
  LinkApi({super.now}) : store = MemoryStorage();

  final MemoryStorage store;
  final calls = <(String, String, Object?)>[];
  var devices = <Map<String, dynamic>>[];
  bool sends = true;

  @override
  MemoryStorage get tokens => store;

  @override
  Future<Map<String, dynamic>> get(String path) async => path == '/notifications/phone' ? phoneState(devices) : await super.get(path);

  @override
  Future<Map<String, dynamic>> post(String path, Object? body) async {
    if (!path.startsWith('/notifications/phone')) return super.post(path, body);
    if (down) throw ApiException('Serveur injoignable');
    calls.add(('POST', path, body));
    if (path.endsWith('/test')) {
      if (!sends) devices = [for (final d in devices) {...d, 'gone': true}];
      return {'sent': sends};
    }
    devices = [phoneJson('d1', (body as Map)['name'] as String)];
    return {...phoneState(devices), 'device': 'd1'};
  }

  @override
  Future<Map<String, dynamic>> delete(String path) async {
    calls.add(('DELETE', path, null));
    devices = [for (final d in devices) if (!path.endsWith('/${d['id']}')) d];
    return phoneState(devices);
  }
}

class _Reports extends IncidentsRepository {
  _Reports(super.api);

  @override
  Future<List<Incident>> mine() async => [];
}

void main() {
  setUp(() => AppSettings.instance.reset());

  group('abonnement', () {
    test('lit le lien de la page, et refuse un lien abîmé', () {
      expect(PhoneLink.read(Uri.parse(linkOf({...subscription, 'autre': 1}))), subscription);
      for (final bad in ['safelens://push', 'safelens://push?d=', 'safelens://push?d=%25%25', linkOf([1]), linkOf({'endpoint': 'x'}), linkOf({'endpoint': 1, 'keys': {'p256dh': 'a', 'auth': 'b'}})]) {
        expect(PhoneLink.read(Uri.parse(bad)), isNull, reason: bad);
      }
    });

    test('la déconnexion délie le téléphone ; la personne suivante n’a rien à refaire', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final api = LinkApi(), phone = PhoneLink(api);
      await phone.resume('u'); // jamais relié : rien à faire
      expect(api.calls, isEmpty);
      await phone.link(subscription, 'u');
      expect(await phone.device(), 'd1');
      await phone.resume('u'); // déjà la bonne personne
      expect(api.calls, hasLength(1));
      expect(await phone.release(), 'd1');
      expect(await phone.release(), isNull); // déjà délié
      await phone.resume('karim');
      expect(api.calls.last.$3, {...subscription, 'name': 'Application mobile'});
      expect(jsonDecode(api.store.phone!), containsPair('user', 'karim'));
      await phone.resume('amira'); // session expirée sans déconnexion, une autre personne se connecte
      expect(api.calls, hasLength(3));
      await phone.unlink('autre');
      expect(api.store.phone, isNotNull);
      await phone.unlink('d1'); // retiré à la main : il ne revient pas tout seul
      await phone.resume('karim');
      expect(api.store.phone, isNull);
      expect(api.calls.where((c) => c.$1 == 'POST'), hasLength(3));
    });
  });

  group('écrans', () {
    const channel = MethodChannel('safelens/device');
    String? pending;
    final opened = <String>[];

    Future<void> settle(WidgetTester t, [int n = 8]) async {
      for (var i = 0; i < n; i++) {
        await t.pump(const Duration(milliseconds: 250));
      }
    }

    Future<void> receive(WidgetTester t, String link) async {
      pending = link;
      await t.binding.defaultBinaryMessenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(const MethodCall('linkOpened')), (_) {});
      await settle(t);
    }

    Future<void> home(WidgetTester t, LinkApi api) async {
      t.view
        ..physicalSize = const Size(393, 1100)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      pending = null;
      opened.clear();
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
        switch (c.method) {
          case 'takeLink':
            final l = pending;
            pending = null;
            return l;
          case 'openLink':
            opened.add((c.arguments as Map)['url'] as String);
            return true;
          case 'name':
            return 'iPhone · iOS 26.1';
        }
        return null;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
      await t.pumpWidget(MaterialApp(theme: SafeLensTheme.light, home: HomeScreen(auth: AuthController(api)..user = person(), repository: _Reports(api), syncEvery: const Duration(days: 1))));
      await settle(t, 4);
    }

    Future<void> leave(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    }

    testWidgets('le lien de la page demande l’accord, puis relie ce téléphone', (t) async {
      final api = LinkApi();
      await home(t, api);
      await receive(t, linkOf(subscription));
      expect(find.text('Relier ce téléphone ?'), findsOneWidget);
      expect(find.textContaining(person().fullName), findsWidgets);
      expect(api.calls, isEmpty);
      await t.tap(find.text('Annuler'));
      await settle(t, 4);
      expect(api.calls, isEmpty);

      await receive(t, linkOf(subscription));
      await t.tap(find.text('Relier'));
      await settle(t);
      expect(api.calls.single.$2, '/notifications/phone/devices');
      expect(api.calls.single.$3, {...subscription, 'name': 'iPhone · iOS 26.1'});
      expect(find.byType(PhoneAlertsScreen), findsOneWidget);
      expect(find.text('Ce téléphone est relié'), findsOneWidget);

      await t.tap(find.byKey(const Key('test-alert')));
      await settle(t, 3);
      expect(find.text('Alerte envoyée. Verrouillez le téléphone pour l’essayer en vrai.'), findsOneWidget);
      // L'icône a été supprimée : l'essai le découvre et remontre les étapes.
      api.sends = false;
      await t.tap(find.byKey(const Key('test-alert')));
      await settle(t, 3);
      expect(find.text('Ce téléphone est relié'), findsNothing);
      expect(find.text('Ne reçoit plus les alertes : à relier à nouveau'), findsOneWidget);
      expect(find.byKey(const Key('open-page')), findsOneWidget);
      await leave(t);
    }, variant: const TargetPlatformVariant({TargetPlatform.iOS, TargetPlatform.android}));

    testWidgets('un lien abîmé ou étranger ne fait rien, une coupure se dit', (t) async {
      final api = LinkApi();
      await home(t, api);
      await receive(t, 'safelens://push?d=abc');
      expect(find.text('Ce lien est abîmé. Recommencez depuis l’icône Alertes.'), findsOneWidget);
      await receive(t, 'https://pirate.tn/push?d=abc');
      await receive(t, 'safelens://autre');
      expect(find.byType(NotificationsScreen), findsNothing);
      await receive(t, linkOf(subscription));
      api.down = true;
      await t.tap(find.text('Relier'));
      await settle(t, 14);
      expect(find.byType(PhoneAlertsScreen), findsNothing);
      expect(api.store.phone, isNull);
      await leave(t);
    });

    testWidgets('toucher l’alerte d’une évacuation ouvre l’appel, même au démarrage', (t) async {
      final api = LinkApi(now: emergencyJson(type: 'evacuation', drill: true, kind: 'fire'));
      await home(t, api);
      await settle(t);
      expect(find.byType(EmergencyScreen), findsOneWidget); // l'appel s'affiche de lui-même
      await receive(t, 'safelens://emergency');
      expect(find.byType(EmergencyScreen), findsOneWidget); // une seule fois
      expect(find.text('Je suis en sécurité'), findsOneWidget);
      await leave(t);
    });

    testWidgets('toucher une autre alerte ouvre la liste', (t) async {
      final api = LinkApi();
      await home(t, api);
      await receive(t, 'safelens://alerts');
      expect(find.byType(NotificationsScreen), findsOneWidget);
      await leave(t);
    });

    testWidgets('les étapes ouvrent la page avec la clé du serveur et la langue ; un téléphone se retire', (t) async {
      final api = LinkApi();
      await home(t, api);
      await t.pumpWidget(MaterialApp(theme: SafeLensTheme.light, home: PhoneAlertsScreen(api: api)));
      await settle(t, 4);
      expect(find.text('Ajoutez-la à l’écran d’accueil'), findsOneWidget);
      expect(find.byKey(const Key('test-alert')), findsNothing);
      await t.tap(find.byKey(const Key('open-page')));
      await settle(t, 2);
      expect(opened, ['https://exemple.tn/alertes/?k=BCle&l=fr']);

      api.devices = [phoneJson('d9', 'Ancien iPhone')];
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(t, 4);
      expect(find.text('Ancien iPhone'), findsOneWidget);
      expect(find.byKey(const Key('open-page')), findsOneWidget); // ce téléphone-ci n'est pas relié
      await t.tap(find.byTooltip('Retirer'));
      await settle(t, 3);
      await t.tap(find.text('Retirer').last);
      await settle(t, 4);
      expect(api.calls.last.$2, '/notifications/phone/devices/d9');
      expect(find.text('Ancien iPhone'), findsNothing);
      await leave(t);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  });
}
