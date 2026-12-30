import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/core/api_client.dart';
import 'package:safelens_mobile/core/i18n.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/features/permits/permit.dart';
import 'package:safelens_mobile/features/permits/permit_detail_screen.dart';
import 'package:safelens_mobile/features/permits/permit_form_screen.dart';
import 'package:safelens_mobile/features/permits/permits_screen.dart';
import 'package:safelens_mobile/features/sites/site.dart';

import 'accounts_test.dart' show MemoryStorage;

String _at(double h) => DateTime.now().toUtc().add(Duration(minutes: (h * 60).round())).toIso8601String();
Map<String, dynamic> _check(String key, String text, {bool critical = true, String value = ''}) => {'key': key, 'text': text, 'critical': critical, 'value': value, 'comment': ''};

Map<String, dynamic> permitJson({
  String id = 'p1',
  String status = 'approved',
  String type = 'confined_space',
  String title = 'Nettoyage du ballon V-3',
  List<String> can = const [],
  bool gasReady = false,
  bool overdue = false,
  List<Map<String, dynamic>> conflicts = const [],
  List<Map<String, dynamic>> gasTests = const [],
  List<Map<String, dynamic>> events = const [],
  String checked = '',
  List<Map<String, dynamic>> weather = const [],
}) =>
    {
      'id': id,
      'reference': 'PT-2026-0003',
      'type': type,
      'title': title,
      'siteId': 's1',
      'siteName': 'El Borma',
      'place': 'Ballon V-3',
      'startAt': _at(overdue ? -5 : -1),
      'endAt': _at(overdue ? -0.2 : 6),
      'requester': {'id': 'u1', 'fullName': 'Sami Ben Ali'},
      'holder': {'id': 'u1', 'fullName': 'Sami Ben Ali'},
      'workers': ['Ali Trabelsi', 'Karim Ayari'],
      'isolations': type == 'confined_space' ? 'Vannes V-31 et V-32 cadenassées' : '',
      'status': status,
      'overdue': overdue,
      'startedAt': const ['active', 'suspended', 'handed_back', 'closed'].contains(status) || overdue ? _at(-1) : null,
      'checks': [
        _check('ppe', 'EPI adaptés portés par toute l’équipe', value: checked),
        _check('attendant', 'Surveillant présent à l’entrée en permanence', value: checked),
        _check('marking', 'Zone balisée, accès contrôlé', critical: false, value: checked),
      ],
      'closing': [_check('people', 'Toute l’équipe est sortie de la zone')],
      'gasRequired': type == 'confined_space' || type == 'hot_work',
      'gasReady': gasReady,
      'gasLimits': {'o2Min': 19.5, 'o2Max': 23.5, 'lelMax': 10, 'h2sMax': 10, 'coMax': 35},
      'gasTests': gasTests,
      'events': [
        {'event': 'requested', 'at': _at(-2), 'by': {'fullName': 'Sami Ben Ali'}, 'comment': ''},
        ...events,
      ],
      'photos': [],
      'conflicts': conflicts,
      'openIncidents': [],
      'weather': weather,
      'can': {for (final a in can) a: true},
    };

Map<String, dynamic> gasJson({double lel = 0, bool ok = true}) =>
    {'o2': 20.9, 'lel': lel, 'h2s': 0, 'co': 1, 'ok': ok, 'problems': [], 'at': _at(0), 'by': {'fullName': 'Sami Ben Ali'}};

const hotWork = {'id': 'p9', 'reference': 'PT-2026-0001', 'type': 'hot_work', 'title': 'Soudure', 'place': 'Rack R-4', 'incompatible': true};

/// Serveur scénarisé : [next] est renvoyé après chaque action.
class PermitApi extends ApiClient {
  PermitApi({required this.permit, this.items = const []}) : super(tokens: MemoryStorage());

  Map<String, dynamic> permit;
  Map<String, dynamic>? next;
  final List<Map<String, dynamic>> items;
  final calls = <(String, Map<String, dynamic>)>[];

  @override
  Future<Map<String, String>> authHeaders() async => {};

  @override
  Future<Map<String, dynamic>> get(String path) async => path == '/permits/types'
      ? {
          'maxHours': 12,
          'types': [
            {'type': 'hot_work', 'hint': 'Soudage, meulage, découpe, flamme nue', 'gasTest': true, 'hseApproval': true, 'isolation': false},
            {'type': 'confined_space', 'hint': 'Cuve, réservoir, fosse, regard', 'gasTest': true, 'hseApproval': true, 'isolation': true},
            {'type': 'height', 'hint': 'Échafaudage, nacelle, toiture, derrick', 'gasTest': false, 'hseApproval': false, 'isolation': false},
          ],
        }
      : permit;

  @override
  Future<List<dynamic>> getList(String path) async => path.startsWith('/sites')
      ? [
          {'id': 's1', 'name': 'Champ d’El Borma', 'kind': 'field'},
          {'id': 's2', 'name': 'Terminal de La Skhira', 'kind': 'terminal'},
        ]
      : path.endsWith('open')
          ? items
          : [];

  @override
  Future<Map<String, dynamic>> post(String path, Object? body) async {
    calls.add((path, (body as Map).cast()));
    return permit = next ?? permit;
  }
}

void main() {
  setUp(AppSettings.instance.reset);
  tearDown(AppSettings.instance.reset);

  Future<void> wait(WidgetTester t, [int ms = 700]) async {
    for (var i = 0; i < ms ~/ 100; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(WidgetTester t, Widget screen) async {
    t.view
      ..physicalSize = const Size(412 * 2, 1600 * 2)
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: SafeLensTheme.light, home: screen));
    await wait(t);
  }

  Future<void> tap(WidgetTester t, String key) async {
    await t.ensureVisible(find.byKey(Key(key)));
    await t.pump();
    await t.tap(find.byKey(Key(key)));
    await wait(t);
  }

  Future<void> type(WidgetTester t, String key, String text) async {
    await t.ensureVisible(find.byKey(Key(key)));
    await t.enterText(find.byKey(Key(key)), text);
    await t.pump();
  }

  void sent(PermitApi api, String path, Map<String, dynamic> body) {
    expect(api.calls.last.$1, path);
    expect(api.calls.last.$2, body);
  }

  Widget detail(PermitApi api) => PermitDetailScreen(repository: PermitsRepository(api), permitId: 'p1');

  testWidgets('liste : ce que je dois faire vient en premier', (t) async {
    final api = PermitApi(permit: permitJson(), items: [
      permitJson(id: 'a', status: 'active', title: 'Peinture du bac', type: 'height'),
      permitJson(id: 'b', status: 'requested', title: 'Soudure du support', type: 'hot_work', can: ['approve', 'reject']),
      permitJson(id: 'c', status: 'suspended', title: 'Curage de la fosse'),
    ]);
    await open(t, PermitsScreen(repository: PermitsRepository(api)));
    expect(find.text('1 à faire par vous'), findsOneWidget);
    expect(find.text('À signer'), findsOneWidget);
    double y(String s) => t.getTopLeft(find.text(s)).dy;
    expect(y('Soudure du support'), lessThan(y('Curage de la fosse')));
    expect(y('Curage de la fosse'), lessThan(y('Peinture du bac')));
    await t.tap(find.text('Terminés'));
    await wait(t);
    expect(find.text('Aucun permis terminé.'), findsOneWidget);
  });

  testWidgets('demande : la consignation est obligatoire dans un espace confiné', (t) async {
    final api = PermitApi(permit: permitJson(status: 'requested'));
    await open(t, PermitFormScreen(repository: PermitsRepository(api), sites: SitesRepository(api), mySites: const {'s1'}, showMap: false));
    await tap(t, 'type-confined_space');
    expect(find.text('Champ d’El Borma'), findsOneWidget); // son seul site est proposé
    await type(t, 'place', 'Ballon V-3');
    await type(t, 'title', 'Nettoyage du ballon');
    await type(t, 'worker', 'Ali Trabelsi, Karim Ayari');
    expect(find.text('Il manque : les consignations.'), findsOneWidget);
    await tap(t, 'send-permit');
    expect(api.calls, isEmpty);

    await type(t, 'isolations', 'Vannes V-31 et V-32 cadenassées');
    await t.tap(find.text('8 h'));
    await tap(t, 'send-permit');
    final (path, body) = api.calls.single;
    expect(path, '/permits');
    expect(body['workers'], ['Ali Trabelsi', 'Karim Ayari']);
    expect(body['siteId'], 's1');
    expect(DateTime.parse(body['endAt'] as String).difference(DateTime.parse(body['startAt'] as String)), const Duration(hours: 8));
    expect(body['clientUuid'], hasLength(36));
    await wait(t, 3000);
  });

  testWidgets('gaz d’abord, puis chaque précaution, puis le départ', (t) async {
    final api = PermitApi(permit: permitJson(can: ['start', 'gasTest', 'cancel']));
    await open(t, detail(api));
    expect(find.byKey(const Key('main-start')), findsNothing);
    await tap(t, 'main-gas');
    await type(t, 'gas-o2', '20,9');
    await type(t, 'gas-lel', '12');
    await type(t, 'gas-h2s', '0');
    await type(t, 'gas-co', '٢'); // clavier arabe
    expect(find.byKey(const Key('gas-warning')), findsOneWidget);
    await type(t, 'gas-lel', '3');
    expect(find.byKey(const Key('gas-warning')), findsNothing);
    api.next = permitJson(can: ['start', 'gasTest', 'cancel'], gasReady: true, gasTests: [gasJson(lel: 3)]);
    await tap(t, 'sheet-send');
    sent(api, '/permits/p1/gas-tests', {'o2': 20.9, 'lel': 3.0, 'h2s': 0.0, 'co': 2.0});

    await tap(t, 'main-start');
    expect(find.byKey(const Key('na-ppe')), findsNothing); // précaution obligatoire
    await tap(t, 'done-ppe');
    await tap(t, 'done-attendant');
    await tap(t, 'na-marking');
    expect(find.text('Encore 1 à confirmer'), findsOneWidget); // « sans objet » demande une raison
    await type(t, 'why-marking', 'Ballon dans une zone fermée');
    api.next = permitJson(status: 'active', can: ['suspend', 'handBack', 'gasTest'], checked: 'ok', gasReady: true);
    await tap(t, 'checks-send');
    expect(api.calls.last.$1, '/permits/p1/start');
    expect(api.calls.last.$2['checks'], contains(equals({'key': 'marking', 'value': 'na', 'comment': 'Ballon dans une zone fermée'})));
    await wait(t, 3000);
    expect(find.byKey(const Key('stop')), findsOneWidget);
    expect(find.byKey(const Key('main-hand-back')), findsOneWidget);
  });

  testWidgets('signature : des travaux incompatibles exigent une explication', (t) async {
    final api = PermitApi(permit: permitJson(status: 'requested', can: ['approve', 'reject'], conflicts: [hotWork]));
    await open(t, detail(api));
    expect(find.byKey(const Key('conflicts')), findsOneWidget);
    await tap(t, 'main-sign');
    await tap(t, 'sheet-send');
    expect(api.calls, isEmpty);
    await type(t, 'sheet-text', 'La soudure attend la sortie de l’équipe');
    api.next = permitJson(status: 'hse_review');
    await tap(t, 'sheet-send');
    sent(api, '/permits/p1/approve', {'comment': 'La soudure attend la sortie de l’équipe'});
    expect(find.text('Le responsable HSE doit encore signer.'), findsOneWidget);
    await wait(t, 3000);
  });

  testWidgets('arrêt du travail en deux appuis', (t) async {
    final api = PermitApi(permit: permitJson(status: 'active', type: 'height', can: ['suspend']));
    await open(t, detail(api));
    await tap(t, 'stop');
    await tap(t, 'quick-Odeur de gaz');
    api.next = permitJson(status: 'suspended', type: 'height', events: [
      {'event': 'suspended', 'at': _at(0), 'by': {'fullName': 'Amira Jlassi'}, 'comment': 'Odeur de gaz'},
    ]);
    await tap(t, 'sheet-send');
    sent(api, '/permits/p1/suspend', {'reason': 'Odeur de gaz'});
    expect(find.descendant(of: find.byKey(const Key('permit-status')), matching: find.text('Odeur de gaz')), findsOneWidget);
    expect(find.byKey(const Key('stop')), findsNothing);
    await wait(t, 4500);
  });

  testWidgets('clôture refusée : dire ce qui reste à faire', (t) async {
    final api = PermitApi(permit: permitJson(status: 'handed_back', can: ['close']));
    await open(t, detail(api));
    await tap(t, 'main-close');
    await tap(t, 'close-false');
    await tap(t, 'sheet-send');
    expect(api.calls, isEmpty);
    await type(t, 'sheet-text', 'Outils restés dans le ballon');
    await tap(t, 'sheet-send');
    sent(api, '/permits/p1/close', {'accepted': false, 'comment': 'Outils restés dans le ballon'});
    await wait(t, 4500);
  });

  testWidgets('en arabe, aucune consigne ne reste en français', (t) async {
    unawaited(AppSettings.instance.setLang(AppLang.ar));
    final api = PermitApi(
        permit: permitJson(status: 'suspended', can: ['resume', 'gasTest'], events: [
      {'event': 'suspended', 'at': _at(0), 'by': null, 'comment': 'Mesure de gaz hors limites : oxygène trop bas (18 %, minimum 19,5 %) ; H2S (12 ppm, limite 10 ppm)'},
    ]));
    await open(t, detail(api));
    // Données saisies par l'équipe, gardées telles quelles.
    const typed = ['Nettoyage', 'PT-2026', 'El Borma', 'Ali Trabelsi', 'Sami Ben Ali', 'Vannes V-31', 'DerrickSafe', '/'];
    final french = t
        .widgetList<Text>(find.byType(Text))
        .map((w) => w.data ?? '')
        .where((s) => RegExp('[a-zéèàêç]{3}').hasMatch(s) && !typed.any(s.contains) && !s.contains('ppm'));
    expect(french, isEmpty);
    expect(find.textContaining('أكسجين منخفض جدًا'), findsWidgets);
  });

  test('refus du serveur traduits', () {
    AppSettings.instance.setLang(AppLang.en).ignore();
    expect(trServer('Trop tôt : ce permis commence à 14:30.'), 'Too early: this permit starts at 14:30.');
    expect(trServer('Travaux incompatibles en même temps sur ce site (PT-2026-0001, PT-2026-0002). Écrivez comment ils sont coordonnés.'),
        startsWith('Incompatible jobs at the same time on this site (PT-2026-0001, PT-2026-0002).'));
    expect(trServer('oxygène trop haut (24 %, maximum 23,5 %) ; gaz inflammable (12 % de la LIE, limite 10 %)'),
        'oxygen too high (24 %, maximum 23,5 %) ; flammable gas (12 % LEL, limit 10 %)');
  });

  test('temps restant et nombres', () {
    final p = Permit.fromJson(permitJson());
    expect(p.timeLeft(p.endAt.subtract(const Duration(hours: 2, minutes: 5))), 'encore 2 h 05');
    expect(p.timeLeft(p.endAt.add(const Duration(minutes: 10))), 'dépassé de 10 min');
    expect(p.timeLeft(p.startAt.subtract(const Duration(hours: 1))), 'commence dans 1 h');
    expect(parseNumber('٢٠٫٩'), 20.9);
    expect(parseNumber('20,9'), 20.9);
    expect(parseNumber(''), isNull);
    expect(number(19.5), '19,5');
  });
}
