import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/core/api_client.dart';
import 'package:safelens_mobile/core/i18n.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/features/auth/user.dart';
import 'package:safelens_mobile/features/ppe/ppe.dart';
import 'package:safelens_mobile/features/ppe/ppe_request_screen.dart';
import 'package:safelens_mobile/features/ppe/ppe_screen.dart';
import 'package:safelens_mobile/features/sites/site.dart';

import 'accounts_test.dart' show MemoryStorage;

String _in(int days) => DateTime.now().add(Duration(days: days)).toUtc().toIso8601String();

Map<String, dynamic> issueJson(String id, String status, {String item = 'gloves', String size = '9', String serial = '', int quantity = 1, String site = 's1', int? replaceIn, String note = ''}) => {
      'id': id,
      'siteId': site,
      'siteName': 'El Borma',
      'item': item,
      'size': size,
      'serial': serial,
      'quantity': quantity,
      'status': status,
      'reason': 'worn',
      'note': note,
      'holderName': 'Sami Ben Ali',
      'givenAt': status == 'requested' ? null : _in(-10),
      'givenBy': {'fullName': 'Amira Jlassi'},
      'replaceAt': replaceIn == null ? null : _in(replaceIn),
      'due': replaceIn != null && replaceIn <= 30,
    };

Map<String, dynamic> unitJson(String id, String serial, String state, {String item = 'harness', String? holder}) =>
    {'id': id, 'siteId': 's1', 'siteName': 'El Borma', 'item': item, 'serial': serial, 'state': state, 'nextCheckAt': _in(state == 'overdue' ? -5 : 8), 'holderName': holder};

Map<String, dynamic> stockJson(String item, String size, int quantity, {bool low = false}) =>
    {'siteId': 's1', 'siteName': 'El Borma', 'item': item, 'size': size, 'quantity': quantity, 'low': low, 'toOrder': low ? 12 : 0};

User userOf(String role) => User.fromJson({'id': 'u1', 'fullName': 'Sami Ben Ali', 'email': 'sami@etap.com.tn', 'role': role, 'siteIds': role == 'hse_manager' ? [] : ['s1']});

class PpeApi extends ApiClient {
  PpeApi({this.mine = const [], this.overview = const {}}) : super(tokens: MemoryStorage());

  final List<Map<String, dynamic>> mine;
  final Map<String, dynamic> overview;
  final calls = <(String, Map<String, dynamic>)>[];

  @override
  Future<Map<String, dynamic>> get(String path) async => path == '/ppe/catalog'
      ? {
          'items': [
            for (final (k, sizes, tracked) in [
              ('helmet', <String>[], false), ('glasses', <String>[], false), ('ear', <String>[], false), ('gloves', ['7', '8', '9', '10', '11'], false), //
              ('boots', ['41', '42', '43'], false), ('vest', ['S', 'M', 'L', 'XL'], false), ('harness', <String>[], true), ('gas_detector', <String>[], true), ('scba', <String>[], true),
            ])
              {'key': k, 'sizes': sizes, 'tracked': tracked},
          ],
        }
      : overview;

  @override
  Future<List<dynamic>> getList(String path) async => path.startsWith('/sites')
      ? [
          {'id': 's1', 'name': 'Champ d’El Borma', 'kind': 'field'},
        ]
      : mine;

  @override
  Future<Map<String, dynamic>> post(String path, Object? body) async {
    calls.add((path, (body as Map).cast<String, dynamic>()));
    return path.contains('/units/') ? unitJson('u1', 'HN-1', body['ok'] == true ? 'ok' : 'out') : issueJson('x', 'given');
  }
}

/// Ce que voit un superviseur : deux demandes, un harnais en retard, un stock bas.
PpeApi bossApi() => PpeApi(mine: [], overview: {
      'issues': [
        issueJson('r1', 'requested', quantity: 3, note: 'Paume déchirée'),
        issueJson('r2', 'requested', item: 'harness', size: ''),
        issueJson('r3', 'requested', site: 's2'), // pas son site
      ],
      'units': [unitJson('u1', 'HN-0098', 'overdue', holder: 'Karim Ayari'), unitJson('u2', 'HN-0141', 'ok'), unitJson('u3', 'GD-1', 'ok', item: 'gas_detector')],
      'stock': [stockJson('gloves', '9', 2, low: true), stockJson('gloves', '10', 40), stockJson('helmet', '', 20)],
    });

List<Map<String, dynamic>> myPpe() => [
      issueJson('g1', 'given', item: 'harness', size: '', serial: 'HN-0141'),
      issueJson('r1', 'requested', note: 'Paume déchirée'),
      issueJson('h1', 'held', item: 'helmet', size: '', replaceIn: 20),
      issueJson('h2', 'held', item: 'boots', size: '42'),
      issueJson('old', 'returned', item: 'vest', size: 'L'),
    ];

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
      ..physicalSize = const Size(412 * 2, 1800 * 2)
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

  Widget screen(PpeApi api, String role, {bool manage = false}) => PpeScreen(repository: PpeRepository(api), user: userOf(role), manage: manage);

  testWidgets('mes EPI : confirmer, annuler, remplacer', (t) async {
    final api = PpeApi(mine: myPpe());
    await open(t, screen(api, 'inspector'));
    expect(find.text('1 à confirmer'), findsOneWidget);
    expect(find.text('Harnais n° HN-0141'), findsOneWidget);
    expect(find.textContaining('À remplacer avant le'), findsOneWidget);
    expect(find.textContaining('Gilet'), findsNothing); // rendu
    expect(find.textContaining('À traiter'), findsNothing); // réservé aux superviseurs
    await tap(t, 'confirm-g1');
    await tap(t, 'cancel-r1');
    expect(api.calls.map((c) => c.$1), ['/ppe/issues/g1/confirm', '/ppe/requests/r1/cancel']);

    await tap(t, 'replace-h2');
    expect(find.byKey(const Key('item-helmet')), findsNothing); // l'EPI est déjà choisi
    await tap(t, 'send-request');
    expect(api.calls, hasLength(2)); // il manque la raison
    await tap(t, 'reason-worn');
    await tap(t, 'send-request');
    expect(api.calls.last.$2, containsPair('replacesId', 'h2'));
    expect(api.calls.last.$2, containsPair('size', '42'));
    await wait(t, 3000);
  });

  testWidgets('demande : la taille est obligatoire, le harnais n’a pas de quantité', (t) async {
    final api = PpeApi();
    await open(t, PpeRequestScreen(repository: PpeRepository(api), sites: SitesRepository(api), mySites: const {'s1'}, showMap: false));
    await tap(t, 'item-gloves');
    await tap(t, 'send-request');
    expect(api.calls, isEmpty);
    await tap(t, 'size-10');
    await tap(t, 'more');
    await tap(t, 'item-harness');
    expect(find.byKey(const Key('quantity')), findsNothing);
    await tap(t, 'item-gloves');
    expect(find.text('1'), findsOneWidget);
    await tap(t, 'size-10');
    await tap(t, 'more');
    await tap(t, 'send-request');
    final (path, body) = api.calls.single;
    expect(path, '/ppe/requests');
    expect(body, containsPair('quantity', 2));
    expect(body, containsPair('item', 'gloves'));
    expect(body['clientUuid'], hasLength(36));
    await wait(t, 3000);
  });

  testWidgets('superviseur : servir une demande sans dépasser le stock', (t) async {
    final api = bossApi();
    await open(t, screen(api, 'supervisor', manage: true));
    expect(find.text('À traiter (3)'), findsOneWidget); // deux demandes de son site et un contrôle
    expect(find.byKey(const Key('request-r3')), findsNothing);
    expect(find.text('Commander 12'), findsOneWidget);
    await tap(t, 'give-r1');
    await tap(t, 'sheet-send');
    expect(api.calls, isEmpty); // 3 paires demandées, 2 en stock
    await tap(t, 'size-10');
    await tap(t, 'sheet-send');
    expect(api.calls.single.$1, '/ppe/issues');
    expect(api.calls.single.$2, {'requestId': 'r1', 'size': '10', 'quantity': 3});
    await wait(t, 3000);

    await tap(t, 'give-r2');
    expect(find.byKey(const Key('pick-u1')), findsNothing); // contrôle dépassé
    expect(find.byKey(const Key('pick-u3')), findsNothing); // un détecteur n'est pas un harnais
    await tap(t, 'pick-u2');
    await tap(t, 'sheet-send');
    expect(api.calls.last.$2, {'requestId': 'r2', 'unitId': 'u2'});
    await wait(t, 3000);
  });

  testWidgets('superviseur : refuser, puis mettre un harnais hors service', (t) async {
    final api = bossApi();
    await open(t, screen(api, 'supervisor', manage: true));
    await tap(t, 'refuse-r1');
    await t.enterText(find.byKey(const Key('sheet-text')), 'Déjà remis hier');
    await t.pump();
    await tap(t, 'sheet-send');
    expect(api.calls.last.$1, '/ppe/requests/r1/refuse');

    await tap(t, 'unit-u1');
    await tap(t, 'check-false');
    expect(find.textContaining('Karim Ayari porte cet équipement'), findsOneWidget);
    await tap(t, 'sheet-send');
    expect(api.calls, hasLength(1)); // décrire le défaut
    await t.enterText(find.byKey(const Key('sheet-text')), 'Couture coupée');
    await t.pump();
    await tap(t, 'sheet-send');
    expect(api.calls.last.$1, '/ppe/units/u1/checks');
    expect(api.calls.last.$2, {'ok': false, 'comment': 'Couture coupée'});
    await wait(t, 4500);
  });

  testWidgets('en arabe, rien ne reste en français', (t) async {
    unawaited(AppSettings.instance.setLang(AppLang.ar));
    for (final manage in [false, true]) {
      final api = manage ? bossApi() : PpeApi(mine: myPpe());
      await open(t, KeyedSubtree(key: UniqueKey(), child: screen(api, 'hse_manager', manage: manage)));
      const typed = ['Paume', 'El Borma', 'Sami', 'Amira', 'Karim'];
      final french = t.widgetList<Text>(find.byType(Text)).map((w) => w.data ?? '').where((s) => RegExp('[a-zéèàêç]{3}').hasMatch(s) && !typed.any(s.contains));
      expect(french, isEmpty);
    }
  });

  test('qui gère le stock', () {
    expect(managesPpe(userOf('supervisor'), 's1'), isTrue);
    expect(managesPpe(userOf('supervisor'), 's2'), isFalse);
    expect(managesPpe(userOf('hse_manager'), 's2'), isTrue);
    expect(managesPpe(userOf('inspector'), 's1'), isFalse);
    AppSettings.instance.setLang(AppLang.en).ignore();
    expect(trServer('N° HN-9 doit être contrôlé avant d’être remis'), 'No. HN-9 must be checked before hand-over');
  });
}
