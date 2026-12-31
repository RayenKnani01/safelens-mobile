import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/core/i18n.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/features/auth/auth_controller.dart';
import 'package:safelens_mobile/features/auth/user.dart';
import 'package:safelens_mobile/features/emergency/emergency.dart';
import 'package:safelens_mobile/features/emergency/emergency_screen.dart';
import 'package:safelens_mobile/features/emergency/evacuation_alert.dart';
import 'package:safelens_mobile/features/emergency/sos_screen.dart';
import 'package:safelens_mobile/features/home/home_screen.dart';
import 'package:safelens_mobile/features/incidents/incident.dart';
import 'package:safelens_mobile/features/incidents/incidents_repository.dart';

import 'emergency_test.dart' show EmergencyApi, emergencyJson, here, nowhere, person;

const exit1 = {'label': 'Escalier 1', 'x': 0.276, 'y': 0.8015}, exit2 = {'label': 'Escalier 2', 'x': 0.6859, 'y': 0.6546}, exit3 = {'label': 'Escalier 3', 'x': 0.2926, 'y': 0.2602};

/// Vrai plan public, avec trois escaliers de secours.
Map<String, dynamic> escapeSite({bool plan = true}) => {
      'id': 's1', 'name': 'El Borma', 'kind': 'field', 'lat': 31.69, 'lng': 9.2, 'zones': [], 'can': {'manage': false, 'edit': true},
      'plan': plan ? {'url': '/sites/s1/plan?v=esc', 'width': 1400, 'height': 848, 'at': '2026-12-31T00:00:00.000Z'} : null,
      'markers': [
        for (final e in [exit1, exit2, exit3]) {'kind': 'exit', ...e},
        {'kind': 'extinguisher', 'label': 'Hall', 'x': 0.28, 'y': 0.6365},
        {'kind': 'assembly', 'label': 'Rassemblement est', 'x': 0.9355, 'y': 0.1154},
        {'kind': 'assembly', 'label': 'Rassemblement ouest', 'x': 0.8125, 'y': 0.173},
      ],
    };

Map<String, dynamic> evacuation({bool drill = false, List<Map<String, dynamic>> avoid = const [], String kind = 'fire', String message = '', bool lead = false, String starter = 'sami', bool active = true, List<Map<String, dynamic>>? people}) =>
    {...emergencyJson(type: 'evacuation', drill: drill, kind: kind, message: message, lead: lead, starter: starter, active: active, people: people), 'evacuate': true, 'avoid': avoid};

class EscapeApi extends EmergencyApi {
  EscapeApi({super.now, this.plan = true});

  final bool plan;

  @override
  Future<Map<String, dynamic>> get(String path) async => path.startsWith('/sites/') ? escapeSite(plan: plan) : super.get(path);

  @override
  Future<Uint8List> bytes(String path) async => File('test/files/plan-escape.jpg').readAsBytesSync();
}

class _Reports extends IncidentsRepository {
  _Reports(super.api);
  @override
  Future<List<Incident>> mine() async => [];
}

void main() {
  /// Ce que le téléphone a dû faire sonner, dans l'ordre ; « stop » : silence.
  final sounds = <String>[];
  setUp(() {
    sounds.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('safelens/device'), (c) async {
      if (c.method == 'alarm') sounds.add(((c.arguments as Map)['asset'] as String).split('/').last);
      if (c.method == 'alarmStop') sounds.add('stop');
      return c.method == 'alarm' ? true : null;
    });
  });
  tearDown(() {
    AppSettings.instance.reset();
    SafeLensColors.dark = false;
  });

  Future<void> beat(WidgetTester t, [int n = 4]) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> show(WidgetTester t, Widget w, {Size size = const Size(400, 860)}) async {
    t.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: SafeLensTheme.light, home: w));
    await beat(t, 2);
  }

  for (final ios in [false, true]) {
    testWidgets('${ios ? 'iPhone' : 'Android'} : une évacuation s’affiche seule en moins de 5 secondes, sonne, et montre les bonnes issues', (t) async {
      final api = EscapeApi();
      // La police des tests est bien plus large que la vraie : il lui faut plus de hauteur pour tout montrer.
      await show(t, HomeScreen(auth: AuthController(api)..user = person(), repository: _Reports(api)), size: const Size(400, 940));
      sounds.clear();
      api.now = evacuation(avoid: [exit3], message: 'près du bac 3');
      await t.pump(const Duration(seconds: 5));
      await beat(t);
      expect(find.byType(EvacuationAlert), findsOneWidget);
      expect(find.text('Évacuez maintenant'), findsOneWidget);
      expect(sounds, ['evacuation.mp3']);
      expect(find.byKey(const Key('exit-Escalier 1')), findsOneWidget);
      expect(find.byKey(const Key('exit-Escalier 3')), findsNothing);
      expect(find.text('N’utilisez pas : Escalier 3'), findsOneWidget);
      expect(find.text('Puis rejoignez : Parking nord'), findsOneWidget);

      // Je réponds : le silence revient, et l'appel s'affiche.
      api.onPost = (_, b) => evacuation(avoid: [exit3], people: [for (final p in api.now!['people'] as List) {...p as Map<String, dynamic>, if ((p['user'] as Map)['id'] == 'u') 'status': 'safe'}]);
      await t.tap(find.byKey(const Key('answer-safe')));
      await beat(t);
      expect(api.posts.single.$1, '/emergencies/e1/answer');
      expect(api.posts.single.$2['status'], 'safe');
      expect(find.byType(EvacuationAlert), findsNothing);
      expect(find.byType(EmergencyScreen), findsOneWidget);
      expect(sounds.last, 'stop');
      Navigator.of(t.element(find.byType(EmergencyScreen))).pop();
      await beat(t);
      await t.pump(const Duration(seconds: 20));
      expect(find.byType(EmergencyScreen), findsNothing);
      expect(sounds.where((s) => s != 'stop'), hasLength(1));
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    }, variant: TargetPlatformVariant.only(ios ? TargetPlatform.iOS : TargetPlatform.android));
  }

  Widget screen(EmergencyApi api, {Role role = Role.inspector, bool alarm = true}) =>
      EmergencyScreen(center: EmergencyCenter(EmergencyRepository(api)), id: 'e1', preview: api.now == null ? null : Emergency.fromJson(api.now!), user: person(role: role), alarm: alarm, locate: nowhere, showMap: false);

  testWidgets('un exercice a son propre son et se dit exercice', (t) async {
    await show(t, screen(EscapeApi(now: evacuation(drill: true, kind: 'unknown'))));
    expect(find.text('Exercice : évacuez'), findsOneWidget);
    expect(sounds, ['drill.mp3']);
    await t.pumpWidget(const SizedBox());
    expect(sounds.last, 'stop');
  });

  testWidgets('son coupé, puis une issue se ferme : l’alarme revient ; retour montre l’appel', (t) async {
    final api = EscapeApi(now: evacuation());
    await show(t, screen(api));
    await t.tap(find.byKey(const Key('alarm-sound')));
    await t.pump();
    expect(sounds, ['evacuation.mp3', 'stop']);
    await t.tap(find.byKey(const Key('exit-Escalier 1'))); // agrandit l'issue sur le plan
    await beat(t);
    api.now = evacuation(avoid: [exit1]);
    await t.pump(const Duration(seconds: 5));
    await beat(t);
    expect(sounds.last, 'evacuation.mp3');
    expect(find.text('N’utilisez pas : Escalier 1'), findsOneWidget);
    await t.binding.handlePopRoute();
    await beat(t);
    expect(find.byType(EvacuationAlert), findsNothing);
    expect(find.text('Êtes-vous en sécurité ?'), findsOneWidget);
    expect(sounds.last, 'stop');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('un SOS ouvert à l’écran devient une évacuation', (t) async {
    final api = EscapeApi(now: emergencyJson());
    await show(t, screen(api, alarm: false), size: const Size(400, 1700));
    expect(sounds, isEmpty);
    api.now = {...emergencyJson(), 'evacuate': true, 'avoid': []};
    await t.pump(const Duration(seconds: 5));
    await beat(t);
    expect(find.byType(EvacuationAlert), findsOneWidget);
    expect(sounds, ['evacuation.mp3']);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('sans plan : sortir par l’issue la plus proche, et le rassemblement', (t) async {
    await show(t, screen(EscapeApi(now: evacuation(), plan: false)));
    expect(find.text('Sortez par l’issue la plus proche, sans courir.'), findsOneWidget);
    expect(find.text('Puis rejoignez : Parking nord'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('celui qui a lancé l’évacuation n’entend pas l’alarme', (t) async {
    final api = EscapeApi();
    await show(t, HomeScreen(auth: AuthController(api)..user = person(role: Role.supervisor), repository: _Reports(api)));
    api.now = evacuation(starter: 'u', lead: true);
    await t.pump(const Duration(seconds: 5));
    await beat(t);
    expect(find.byType(EvacuationAlert), findsNothing);
    expect(sounds.where((s) => s != 'stop'), isEmpty);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('superviseur : barrer une issue en lançant, jamais la dernière, puis en changer', (t) async {
    final api = EscapeApi();
    api.onPost = (path, b) => evacuation(starter: 'u', lead: true, avoid: [for (final a in b['avoid'] as List? ?? const []) {'label': 'Escalier', ...a as Map<String, dynamic>}]);
    await show(t, SosScreen(center: EmergencyCenter(EmergencyRepository(api)), user: person(role: Role.supervisor), locate: here, showMap: false), size: const Size(400, 1500));
    await t.tap(find.byKey(const Key('evacuate')));
    await beat(t);
    bool open(int i) => t.widget<FilterChip>(find.byKey(Key('avoid-$i'))).onSelected != null;
    await t.tap(find.byKey(const Key('avoid-0')));
    await t.pump();
    await t.tap(find.byKey(const Key('avoid-1')));
    await t.pump();
    expect([open(0), open(1), open(2)], [true, true, false]); // il en reste toujours une
    await t.tap(find.byKey(const Key('avoid-1')));
    await t.pump();
    await t.tap(find.byKey(const Key('start-evacuation')));
    await beat(t);
    expect(api.posts.single.$2, {'type': 'evacuation', 'siteId': 's1', 'avoid': [{'x': 0.276, 'y': 0.8015}]});
    expect(find.byType(EvacuationAlert), findsNothing);
    await t.ensureVisible(find.byKey(const Key('edit-exits')));
    await t.tap(find.byKey(const Key('edit-exits')));
    await beat(t);
    await t.tap(find.byKey(const Key('avoid-0')));
    await t.pump();
    await t.tap(find.byKey(const Key('send-exits')));
    await beat(t);
    expect(api.posts.last.$1, '/emergencies/e1/details');
    expect(api.posts.last.$2, {'avoid': []});
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('en arabe et en grand texte, rien ne déborde', (t) async {
    AppSettings.instance.setLang(AppLang.ar).ignore();
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await show(t, Directionality(textDirection: TextDirection.rtl, child: screen(EscapeApi(now: evacuation(avoid: [exit3], message: 'près du bac 3')))), size: const Size(360, 760));
    expect(find.text(tr('Évacuez maintenant')), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
}
