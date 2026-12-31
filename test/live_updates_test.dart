import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/core/api_client.dart';
import 'package:safelens_mobile/core/i18n.dart';
import 'package:safelens_mobile/core/live.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/core/ui.dart';
import 'package:safelens_mobile/features/auth/auth_controller.dart';
import 'package:safelens_mobile/features/emergency/auto_evacuation_screen.dart';
import 'package:safelens_mobile/features/emergency/emergency.dart';
import 'package:safelens_mobile/features/emergency/emergency_screen.dart';
import 'package:safelens_mobile/features/emergency/evacuation_alert.dart';
import 'package:safelens_mobile/features/home/home_screen.dart';
import 'package:safelens_mobile/features/incidents/incident.dart';
import 'package:safelens_mobile/features/incidents/incidents_repository.dart';
import 'package:safelens_mobile/features/notifications/app_notification.dart';
import 'package:safelens_mobile/features/notifications/notifications_screen.dart';

import 'emergency_test.dart' show person;
import 'evacuation_alert_test.dart' show EscapeApi, evacuation;

/// Rapport dont l'analyse a vu un feu.
Map<String, dynamic> dangerJson({String id = 'i1', String status = 'counting', double left = 15, String? site = 'El Borma', String kind = 'fire'}) => {
      'id': id, 'reference': 'INC-2026-0001', 'title': 'Feu au bac 3', 'status': 'draft', 'type': 'fire', 'severity': 'critical', 'occurredAt': '2026-12-31T02:00:00.000Z', 'canEdit': true,
      'evacuation': {'status': status, 'kind': kind, 'siteId': site == null ? null : 's1', 'siteName': site, 'secondsLeft': left, 'avoid': [], 'emergencyId': null},
    };

class DangerApi extends EscapeApi {
  Map<String, dynamic> report = dangerJson();
  final decided = <Map<String, dynamic>>[];
  Map<String, dynamic> Function(Map<String, dynamic> body)? onDecide;

  @override
  Future<List<dynamic>> getList(String path) async => path == '/incidents/evacuation/mine' ? [report] : super.getList(path);

  @override
  Future<Map<String, dynamic>> get(String path) async => path.startsWith('/incidents/') ? report : super.get(path);

  @override
  Future<Map<String, dynamic>> post(String path, Object? body) async {
    if (!path.endsWith('/evacuation')) return super.post(path, body);
    decided.add({...body! as Map<String, dynamic>});
    return report = onDecide?.call(decided.last) ?? dangerJson(status: 'cancelled', left: 0);
  }
}

class _Reports extends IncidentsRepository {
  _Reports(super.api);
  @override
  Future<List<Incident>> mine() async => [];
}

class _Notes extends NotificationsRepository {
  _Notes(super.api);
  int reads = 0;
  @override
  Future<({List<AppNotification> items, int unread})> list() async {
    reads++;
    return (items: <AppNotification>[], unread: 0);
  }
}

void main() {
  tearDown(() => AppSettings.instance.reset());

  group('liaison en direct', () {
    late HttpServer server;
    final hello = <String>[];
    final sockets = <WebSocket>[];
    var refuse = false;

    setUp(() async {
      hello.clear();
      sockets.clear();
      refuse = false;
      HttpOverrides.global = null; // les tests d'écran coupent le réseau ; ici, un vrai serveur local
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) async {
        final ws = await WebSocketTransformer.upgrade(r);
        sockets.add(ws);
        ws.listen((m) {
          hello.add('${(jsonDecode('$m') as Map)['token']}');
          refuse ? ws.close(4401) : ws.add('{"ready":true}');
        });
      });
    });
    tearDown(() => server.close(force: true));

    Live open() => Live(url: () => 'ws://127.0.0.1:${server.port}/live', token: () async => 'jeton', connect: WebSocket.connect);
    Future<void> until(bool Function() ok) async {
      for (var k = 0; k < 400 && !ok(); k++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(ok(), isTrue);
    }

    test('présente son jeton, reçoit ce qui change, et revient après une coupure', () async {
      final live = open(), heard = <Set<String>?>[];
      live
        ..listen(heard.add)
        ..start();
      await until(() => live.connected.value);
      expect(hello, ['jeton']);
      final soon = live.next('permits');
      sockets.last.add('{"changed":["incidents","actions"]}');
      sockets.last.add('pas du json');
      sockets.last.add('{"changed":["permits"]}');
      await soon;
      expect(heard, [{'incidents', 'actions'}, {'permits'}]);
      await sockets.last.close();
      await until(() => !live.connected.value);
      await until(() => live.connected.value); // une seconde plus tard
      expect(heard.last, isNull); // tout a pu changer pendant la coupure
      expect(hello, hasLength(2));
      live.stop();
      expect(live.connected.value, isFalse);
    });

    test('session fermée par le serveur : n’insiste pas', () async {
      refuse = true;
      final live = open()..start();
      await until(() => hello.isNotEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      expect(hello, hasLength(1));
      expect(live.connected.value, isFalse);
      live.stop();
    });
  });

  Future<void> show(WidgetTester t, Widget w) async {
    t.view
      ..physicalSize = const Size(400, 860)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: SafeLensTheme.light, home: w));
    await t.pump(const Duration(milliseconds: 300));
  }

  Future<void> beat(WidgetTester t, [int n = 4]) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
  }

  testWidgets('un écran se relit seul quand son sujet change, une fois pour plusieurs annonces', (t) async {
    final api = DangerApi(), notes = _Notes(api);
    await show(t, Scaffold(body: NotificationsScreen(repository: notes, onOpen: (_) async {})));
    expect(notes.reads, 1);
    api.live
      ..tell({'permits'})
      ..tell({'notifications'})
      ..tell({'notifications', 'incidents'});
    await t.pump(const Duration(milliseconds: 200));
    expect(notes.reads, 2);
    api.live.tell(null);
    await t.pump(const Duration(milliseconds: 200));
    expect(notes.reads, 3);
    await t.pumpWidget(const SizedBox());
    api.live.tell(null); // écran fermé
    await t.pump(const Duration(milliseconds: 200));
    expect(notes.reads, 3);
  });

  Widget asking(DangerApi api) => Builder(
      builder: (c) => TextButton(onPressed: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => AutoEvacuationScreen(repository: IncidentsRepository(api), incident: Incident.fromJson(api.report), showMap: false))), child: const Text('go')));

  testWidgets('compte à rebours : français et arabe, le retour ne ferme rien, puis annulation', (t) async {
    final api = DangerApi();
    await show(t, asking(api));
    await t.tap(find.text('go'));
    await beat(t);
    expect(find.text('Danger grave : feu'), findsOneWidget);
    expect(find.text('خطر جسيم'), findsOneWidget);
    expect(find.text('El Borma'), findsOneWidget);
    expect(find.text('15'), findsOneWidget);
    await t.binding.handlePopRoute();
    await beat(t);
    expect(find.byType(AutoEvacuationScreen), findsOneWidget);
    await t.tap(find.byKey(const Key('evacuation-cancel')));
    await beat(t);
    expect(api.decided, [{'action': 'cancel'}]);
    expect(find.byType(AutoEvacuationScreen), findsNothing);
  });

  testWidgets('lancer tout de suite ; déjà partie, l’écran s’efface devant l’alarme', (t) async {
    final api = DangerApi()..onDecide = (_) => throw ApiException('déjà lancée', statusCode: 409);
    await show(t, asking(api));
    await t.tap(find.text('go'));
    await beat(t);
    await t.tap(find.byKey(const Key('evacuate-now')));
    await beat(t);
    expect(api.decided, [{'action': 'now'}]);
    expect(find.byType(AutoEvacuationScreen), findsNothing);
  });

  testWidgets('site inconnu : rien ne part sans choisir ; ensuite le compte commence', (t) async {
    final api = DangerApi()..report = dangerJson(status: 'asking', left: 0, site: null);
    api.onDecide = (_) => dangerJson(site: 'El Borma');
    await show(t, asking(api));
    await t.tap(find.text('go'));
    await beat(t);
    expect(find.text('Quel site faut-il évacuer ?'), findsOneWidget);
    expect(find.byKey(const Key('evacuate-now')), findsNothing);
    await t.tap(find.byKey(const Key('evacuation-site')));
    await beat(t);
    await t.tap(find.text('El Borma').last);
    await beat(t);
    await t.tap(find.byType(GradientButton));
    await beat(t);
    expect(api.decided, [{'action': 'site', 'siteId': 's1'}]);
    expect(find.text('Évacuation dans'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('formulaire quitté : la question s’affiche sur l’accueil, puis l’alarme sonne aussi chez l’auteur', (t) async {
    final api = DangerApi();
    await show(t, HomeScreen(auth: AuthController(api)..user = person(), repository: _Reports(api), syncEvery: const Duration(days: 1)));
    api.live.tell({'incidents'});
    await beat(t);
    expect(find.byType(AutoEvacuationScreen), findsOneWidget);
    api.live.tell({'incidents'}); // pas une deuxième fois
    await beat(t);
    expect(find.byType(AutoEvacuationScreen), findsOneWidget);

    api
      ..now = {...evacuation(starter: 'u'), 'auto': true}
      ..report = dangerJson(status: 'started', left: 0);
    api.live.tell({'emergencies', 'incidents'});
    await beat(t, 6);
    expect(find.byType(EvacuationAlert), findsOneWidget);
    expect(find.text('أخلوا المكان الآن'), findsOneWidget);
    expect(find.byType(AutoEvacuationScreen, skipOffstage: false), findsNothing);
    expect(find.byType(EmergencyScreen), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  test('l’alarme sonne chez l’auteur d’un rapport, pas chez le responsable qui a lancé l’évacuation', () {
    expect(Emergency.fromJson({...evacuation(starter: 'u'), 'auto': true}).ringsFor('u'), isTrue);
    expect(Emergency.fromJson(evacuation(starter: 'u')).ringsFor('u'), isFalse);
  });

  testWidgets('téléphone en arabe : une seule fois en arabe', (t) async {
    AppSettings.instance.setLang(AppLang.ar).ignore(); // sans attendre : le stockage du téléphone n'existe pas ici
    final api = DangerApi();
    await show(t, asking(api));
    await t.tap(find.text('go'));
    await beat(t);
    expect(find.byType(ArabicLine), findsNothing);
    expect(find.text('الإخلاء بعد'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
