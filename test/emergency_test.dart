import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/core/api_client.dart';
import 'package:safelens_mobile/core/i18n.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/core/token_storage.dart';
import 'package:safelens_mobile/features/auth/auth_controller.dart';
import 'package:safelens_mobile/features/auth/user.dart';
import 'package:safelens_mobile/features/emergency/emergency.dart';
import 'package:safelens_mobile/features/emergency/emergency_screen.dart';
import 'package:safelens_mobile/features/emergency/sos_screen.dart';
import 'package:safelens_mobile/features/home/home_screen.dart';
import 'package:safelens_mobile/features/incidents/incident.dart';
import 'package:safelens_mobile/features/incidents/incidents_repository.dart';
import 'package:safelens_mobile/features/sites/site.dart';

Map<String, dynamic> personJson(String id, String name, String status, {bool? reachable, Map<String, dynamic>? position, String? by}) => {
      'user': {'id': id, 'fullName': name},
      'role': 'inspector',
      'status': status,
      'at': status == 'waiting' ? null : DateTime.now().toUtc().toIso8601String(),
      'by': by == null ? null : {'id': 'x', 'fullName': by},
      'note': '',
      'position': position,
      'reachable': reachable,
    };

/// Alerte comme la renvoie le serveur, calculée à partir des personnes.
Map<String, dynamic> emergencyJson({
  String id = 'e1',
  String type = 'sos',
  bool drill = false,
  bool active = true,
  bool lead = false,
  String kind = 'unknown',
  String message = '',
  String me = 'u',
  String starter = 'sami',
  String outcome = '',
  String comment = '',
  int? completeAfter,
  List<Map<String, dynamic>>? people,
}) {
  final all = people ??
      [
        personJson('sami', 'Sami Ben Ali', 'help', position: {'lat': 31.7, 'lng': 9.2, 'accuracy': 8}),
        personJson('u', 'Amira Trabelsi', 'waiting'),
        personJson('k', 'Karim Jlassi', 'waiting', reachable: lead ? false : null),
      ];
  int n(String s) => all.where((p) => p['status'] == s).length;
  return {
    'id': id, 'reference': 'URG-2026-0001', 'siteId': 's1', 'siteName': 'El Borma', 'assemblyPoint': 'Parking nord', 'emergencyPhone': '75 123 456',
    'type': type, 'drill': drill, 'kind': kind, 'message': message, 'active': active,
    'startedBy': {'id': starter, 'fullName': starter == 'sami' ? 'Sami Ben Ali' : 'Amira Trabelsi'},
    'startedAt': DateTime.now().subtract(const Duration(minutes: 3)).toUtc().toIso8601String(),
    'position': type == 'sos' ? {'lat': 31.7, 'lng': 9.2, 'accuracy': 8} : null,
    'counts': {'waiting': n('waiting'), 'safe': n('safe'), 'help': n('help'), 'away': n('away'), 'total': all.length},
    'mine': all.where((p) => (p['user'] as Map)['id'] == me).firstOrNull?['status'],
    'closedAt': active ? null : DateTime.now().toUtc().toIso8601String(), 'closedBy': active ? null : {'id': 'k', 'fullName': 'Karim Jlassi'},
    'outcome': outcome, 'comment': comment, 'completeAfter': completeAfter, 'can': {'lead': lead && active, 'falseAlarm': active && starter == me}, 'people': all, 'events': [],
  };
}

const siteJson = {'id': 's1', 'name': 'El Borma', 'kind': 'field', 'lat': 31.69, 'lng': 9.2, 'distanceKm': 1.2, 'emergencyPhone': '75 123 456', 'assemblyPoint': 'Parking nord'};

/// Serveur simulé : [down] coupe le réseau.
class EmergencyApi extends ApiClient {
  EmergencyApi({this.now, this.sites = const [siteJson]}) : super(tokens: TokenStorage());

  bool down = false;
  Map<String, dynamic>? now;
  List<Map<String, dynamic>> sites;
  final posts = <(String, Map<String, dynamic>)>[];
  Map<String, dynamic> Function(String path, Map<String, dynamic> body)? onPost;

  @override
  Future<Map<String, String>> authHeaders() async => {};

  void _net() => down ? throw ApiException('Serveur injoignable') : null;

  @override
  Future<List<dynamic>> getList(String path) async {
    _net();
    return path.startsWith('/sites') ? sites : [if (now?['active'] == true) now];
  }

  @override
  Future<Map<String, dynamic>> get(String path) async {
    _net();
    return path.startsWith('/emergencies/') ? now! : {'items': [], 'unread': 0};
  }

  @override
  Future<Map<String, dynamic>> post(String path, Object? body) async {
    _net();
    if (!path.startsWith('/emergencies')) return {};
    final b = {...?(body as Map<String, dynamic>?)};
    posts.add((path, b));
    return now = onPost?.call(path, b) ?? now ?? emergencyJson(starter: 'u', people: [personJson('u', 'Amira Trabelsi', 'help'), personJson('k', 'Karim Jlassi', 'waiting')]);
  }
}

class _WithNotes extends EmergencyApi {
  _WithNotes(this.notes);
  final List<Map<String, dynamic>> notes;

  @override
  Future<Map<String, dynamic>> get(String path) async => path.startsWith('/notifications') ? {'items': notes, 'unread': notes.length} : super.get(path);
}

class _Reports extends IncidentsRepository {
  _Reports(super.api);
  @override
  Future<List<Incident>> mine() async => [];
}

User person({Role role = Role.inspector, Set<String> sites = const {'s1'}}) => User(id: 'u', fullName: 'Amira Trabelsi', email: 'a@etap.tn', role: role, siteIds: sites);

Stream<Fix> here({bool ask = true}) => Stream.value(const Fix(31.7, 9.2, 8));
Stream<Fix> nowhere({bool ask = true}) => const Stream.empty();

void main() {
  tearDown(() {
    AppSettings.instance.reset();
    SafeLensColors.dark = false;
  });

  Future<void> hold(WidgetTester t, Duration d) async {
    final g = await t.startGesture(t.getCenter(find.byKey(const Key('sos-hold'))));
    await t.pump();
    await t.pump(d);
    await g.up();
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
  }

  Future<void> show(WidgetTester t, Widget w) async {
    t.view
      ..physicalSize = const Size(400, 1700)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: SafeLensTheme.light, home: w));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  }

  test('site à prévenir : le plus proche, ou un des miens presque aussi près', () {
    Site s(String id, double km) => Site(id: id, name: id, kind: SiteKind.field, distanceKm: km);
    expect(emergencySite([s('a', 3), s('b', 12)], {'b'})?.id, 'b');
    expect(emergencySite([s('a', 3), s('b', 40)], {'b'})?.id, 'a');
    expect(emergencySite([s('a', 80), s('b', 90)], {'b'})?.id, 'b'); // loin de tout : son seul site
    expect(emergencySite([s('a', 80), s('b', 90)], {'a', 'b'}), isNull);
  });

  testWidgets('un appui court n’envoie rien ; deux secondes préviennent le site avec la position', (t) async {
    final api = EmergencyApi();
    final center = EmergencyCenter(EmergencyRepository(api));
    await show(t, SosScreen(center: center, user: person(), locate: here, showMap: false));
    expect(find.text('El Borma'), findsOneWidget);
    expect(find.text('Position trouvée (à 8 m près)'), findsOneWidget);
    expect(find.byKey(const Key('call-198')), findsOneWidget);
    expect(find.byKey(const Key('evacuate')), findsNothing); // réservé aux responsables
    await hold(t, const Duration(milliseconds: 900));
    expect(api.posts, isEmpty);
    await hold(t, const Duration(milliseconds: 2100));
    expect(api.posts.first.$1, '/emergencies');
    expect(api.posts.first.$2, containsPair('type', 'sos'));
    expect(api.posts.first.$2, containsPair('siteId', 's1'));
    expect(api.posts.first.$2, containsPair('lat', 31.7));
    expect(find.byType(EmergencyScreen), findsOneWidget);
    expect(find.text('Votre SOS est parti'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('sans réseau : on dit que rien n’est parti, on propose d’appeler, et le SOS part au retour', (t) async {
    final calls = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('safelens/device'), (c) async {
      if (c.method == 'call') calls.add((c.arguments as Map)['number'] as String);
      return true;
    });
    final api = EmergencyApi();
    final center = EmergencyCenter(EmergencyRepository(api));
    await show(t, SosScreen(center: center, user: person(), locate: nowhere, showMap: false));
    api.down = true;
    await hold(t, const Duration(milliseconds: 2100));
    expect(find.text('Votre SOS n’est pas encore parti'), findsOneWidget);
    expect(find.text('Votre SOS est parti'), findsNothing);
    await t.tap(find.byKey(const Key('call-75 123 456')));
    expect(calls, ['75123456']);
    await t.pump(const Duration(seconds: 5));
    expect(find.byKey(const Key('sos-waiting')), findsOneWidget);
    api.down = false;
    await t.pump(const Duration(seconds: 5));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(EmergencyScreen), findsOneWidget);
    expect(api.posts.where((p) => p.$1 == '/emergencies'), hasLength(1));
    expect(center.pending, isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('le serveur ne connaît pas le site : on le demande, puis le SOS part', (t) async {
    final api = EmergencyApi(sites: [{...siteJson, 'distanceKm': null}, {...siteJson, 'id': 's2', 'name': 'Nawara', 'distanceKm': null}]);
    api.onPost = (path, b) => b['siteId'] == null ? throw ApiException('Indiquez le site', statusCode: 400, code: 'site_needed') : emergencyJson(starter: 'u', people: [personJson('u', 'Amira Trabelsi', 'help')]);
    final center = EmergencyCenter(EmergencyRepository(api));
    await show(t, SosScreen(center: center, user: person(sites: {'s1', 's2'}), locate: nowhere, showMap: false));
    await hold(t, const Duration(milliseconds: 2100));
    expect(find.text('Choisissez le site à prévenir.'), findsOneWidget);
    await t.tap(find.byKey(const Key('sos-choose')));
    await t.pump(const Duration(milliseconds: 500));
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('Nawara'));
    await t.pump(const Duration(milliseconds: 500));
    await t.pump(const Duration(milliseconds: 500));
    expect(api.posts.last.$2['siteId'], 's2');
    expect(find.byType(EmergencyScreen), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('répondre à l’appel, même sans réseau', (t) async {
    final api = EmergencyApi(now: emergencyJson());
    api.onPost = (path, b) => emergencyJson(people: [personJson('sami', 'Sami Ben Ali', 'help'), personJson('u', 'Amira Trabelsi', b['status'] as String), personJson('k', 'Karim Jlassi', 'waiting')]);
    final center = EmergencyCenter(EmergencyRepository(api));
    await show(t, EmergencyScreen(center: center, id: 'e1', user: person(), locate: here, showMap: false));
    expect(find.text('Sami Ben Ali a besoin d’aide · il y a 3 min'), findsOneWidget);
    expect(find.text('1 sur 3 ont répondu'), findsOneWidget);
    expect(find.text('Parking nord'), findsOneWidget);
    expect(find.text('à 0 m de vous'), findsOneWidget);
    expect(find.byKey(const Key('close-emergency')), findsNothing);
    api.down = true;
    await t.tap(find.byKey(const Key('answer-safe')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('answer-unsent')), findsOneWidget);
    expect(find.text('Vous êtes en sécurité'), findsOneWidget);
    api.down = false;
    await t.pump(const Duration(seconds: 5));
    await t.pump();
    expect(find.byKey(const Key('answer-unsent')), findsNothing);
    expect(api.posts.single.$2, containsPair('status', 'safe'));
    expect(find.text('2 sur 3 ont répondu'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('le responsable répond pour quelqu’un, rappelle et termine avec une raison', (t) async {
    final api = EmergencyApi(now: emergencyJson(lead: true, me: 'boss'));
    final center = EmergencyCenter(EmergencyRepository(api));
    await show(t, EmergencyScreen(center: center, id: 'e1', user: person(role: Role.hseManager, sites: {}), locate: nowhere, showMap: false));
    expect(find.text('Êtes-vous en sécurité ?'), findsNothing); // pas sur le site
    expect(find.text('Son téléphone ne sonne pas si DerrickSafe est fermé : appelez-le.'), findsOneWidget);
    await t.tap(find.byKey(const Key('person-k')));
    await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 3));
    await t.tap(find.text('En sécurité : je l’ai vu ou joint'));
    await t.pump(const Duration(seconds: 1));
    expect(api.posts.last.$1, '/emergencies/e1/people/k');
    expect(api.posts.last.$2, {'status': 'safe'});
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byKey(const Key('remind')));
    await t.pump(const Duration(milliseconds: 300));
    expect(api.posts.last.$1, '/emergencies/e1/remind');
    await t.ensureVisible(find.byKey(const Key('close-emergency')));
    await t.tap(find.byKey(const Key('close-emergency')));
    await t.pump(const Duration(milliseconds: 500));
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.byKey(const Key('sheet-send')));
    await t.pump();
    expect(api.posts.last.$1, '/emergencies/e1/remind'); // la raison est obligatoire
    api.onPost = (_, b) => emergencyJson(active: false, outcome: 'resolved', comment: b['comment'] as String);
    await t.enterText(find.byKey(const Key('sheet-text')), 'Sami est à l’infirmerie');
    await t.pump();
    await t.tap(find.byKey(const Key('sheet-send')));
    await t.pump(const Duration(milliseconds: 500));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Alerte terminée'), findsOneWidget);
    expect(find.text('Sami est à l’infirmerie'), findsOneWidget);
    expect(find.byKey(const Key('close-emergency')), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('superviseur : lancer un exercice, clairement annoncé', (t) async {
    final api = EmergencyApi();
    api.onPost = (_, b) => emergencyJson(type: 'evacuation', drill: b['drill'] == true, lead: true, starter: 'u');
    final center = EmergencyCenter(EmergencyRepository(api));
    await show(t, SosScreen(center: center, user: person(role: Role.supervisor), locate: here, showMap: false));
    await t.tap(find.byKey(const Key('drill')));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.byKey(const Key('start-evacuation')));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
    expect(api.posts.single.$2, {'type': 'evacuation', 'siteId': 's1', 'drill': true});
    expect(find.text('Ceci est un exercice : répondez comme pour une vraie alerte.'), findsOneWidget);
    expect(find.byKey(const Key('call-198')), findsNothing); // pas de secours à appeler pour un exercice
    await t.pumpWidget(const SizedBox());
  });

  for (final ios in [false, true]) {
    testWidgets('accueil ${ios ? 'iPhone' : 'Android'} : SOS visible, l’alerte s’ouvre seule une fois, puis un bandeau', (t) async {
      final api = EmergencyApi();
      final auth = AuthController(api)..user = person();
      await show(t, HomeScreen(auth: auth, repository: _Reports(api), syncEvery: const Duration(seconds: 20)));
      expect(find.byKey(const Key('sos')), findsOneWidget);
      expect(find.byKey(const Key('banner-emergency')), findsNothing);
      api.now = emergencyJson();
      await t.pump(const Duration(seconds: 10));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 300));
      }
      expect(find.text('Êtes-vous en sécurité ?'), findsOneWidget);
      Navigator.of(t.element(find.byType(EmergencyScreen))).pop();
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 300));
      }
      expect(find.byType(EmergencyScreen), findsNothing);
      await t.pump(const Duration(seconds: 20));
      await t.pump(const Duration(seconds: 1));
      expect(find.byType(EmergencyScreen), findsNothing); // pas une deuxième fois
      expect(find.text('Répondez à l’appel'), findsOneWidget);
      await t.tap(find.text(tr('Profil')).last);
      await t.pump(const Duration(seconds: 1));
      expect(find.byKey(const Key('banner-emergency')), findsOneWidget); // sur tous les onglets
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    }, variant: TargetPlatformVariant.only(ios ? TargetPlatform.iOS : TargetPlatform.android));
  }

  testWidgets('iPhone : toucher la notification d’un exercice ouvre l’appel ; une notification inconnue le dit', (t) async {
    Map<String, dynamic> note(String id, String kind, String title, {String? target}) =>
        {'id': id, 'kind': kind, 'title': title, 'body': '', 'targetId': target, 'read': false, 'createdAt': DateTime.now().toUtc().toIso8601String()};
    final api = _WithNotes([
      note('n1', 'emergency_drill', 'EXERCICE · El Borma : répondez à l’appel', target: 'e1'),
      note('n2', 'module_de_demain', 'Nouveauté du serveur', target: 'x'),
    ]);
    await show(t, HomeScreen(auth: AuthController(api)..user = person(), repository: _Reports(api), syncEvery: const Duration(days: 1)));
    await t.tap(find.text(tr('Alertes')).last);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
    await t.tap(find.text('Nouveauté du serveur'));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('À ouvrir sur le site web, ou dans une version plus récente de DerrickSafe.'), findsOneWidget);
    api.now = emergencyJson(type: 'evacuation', drill: true, kind: 'fire');
    await t.tap(find.text('EXERCICE · El Borma : répondez à l’appel'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
    expect(find.byType(EmergencyScreen), findsOneWidget);
    expect(find.text('Je suis sorti, en sécurité'), findsOneWidget); // un exercice ouvre l'alarme et le plan
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  test('blanc lisible sur les couleurs de l’urgence', () {
    double lum(Color c) => c.computeLuminance();
    for (final c in [emergencyRed, drillBlue, safeGreen, SafeLensColors.night]) {
      expect(1.05 / (lum(c) + 0.05), greaterThanOrEqualTo(4.5), reason: '$c');
    }
  });
}
