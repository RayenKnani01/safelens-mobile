import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:safelens_mobile/core/api_client.dart';
import 'package:safelens_mobile/core/i18n.dart';
import 'package:safelens_mobile/core/offline_cache.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/features/auth/user.dart';
import 'package:safelens_mobile/features/emergency/emergency.dart';
import 'package:safelens_mobile/features/emergency/emergency_screen.dart';
import 'package:safelens_mobile/features/incidents/incident.dart';
import 'package:safelens_mobile/features/incidents/incident_detail_screen.dart';
import 'package:safelens_mobile/features/incidents/incidents_repository.dart';
import 'package:safelens_mobile/features/incidents/new_incident_screen.dart';
import 'package:safelens_mobile/features/offline/local_report.dart';
import 'package:safelens_mobile/features/permits/permit.dart';
import 'package:safelens_mobile/features/permits/permit_form_screen.dart';
import 'package:safelens_mobile/features/sites/site.dart';
import 'package:safelens_mobile/features/sites/site_board.dart';
import 'package:safelens_mobile/features/sites/site_plan.dart';
import 'package:safelens_mobile/features/sites/site_screen.dart';

import 'accounts_test.dart' show MemoryStorage;
import 'emergency_test.dart' show emergencyJson, nowhere, person;
import 'incidents_test.dart' show incidentJson;
import 'permits_test.dart' show PermitApi, permitJson;

const zonesJson = [
  {'id': 'z1', 'name': 'Puits EB-12', 'kind': 'well', 'x': 0.86, 'y': 0.71},
  {'id': 'z2', 'name': 'Bacs de stockage', 'kind': 'tank', 'x': 0.22, 'y': 0.34},
  {'id': 'z3', 'name': 'Séparation', 'kind': 'process', 'x': 0.68, 'y': 0.34},
  {'id': 'z4', 'name': 'Atelier', 'kind': 'workshop', 'x': 0.17, 'y': 0.72},
  {'id': 'z5', 'name': 'Base vie', 'kind': 'living', 'x': null, 'y': null},
];

Map<String, dynamic> siteDetailJson({String id = 's1', String name = 'Champ d’El Borma', bool plan = true}) => {
      'id': id, 'name': name, 'code': 'ELB', 'kind': 'field', 'location': 'Tataouine', 'operator': 'SITEP', 'lat': 31.69, 'lng': 9.2, 'approximate': false,
      'assemblyPoint': 'Parking nord', 'emergencyPhone': '75 123 456', 'active': true, 'closedAt': null, 'closedReason': '',
      'zones': zonesJson,
      'plan': plan ? {'url': '/sites/$id/plan?v=ab12', 'width': 1200, 'height': 733, 'at': '2026-12-29T10:00:00.000Z'} : null,
      'markers': [
        {'kind': 'assembly', 'label': 'Parking nord', 'x': 0.93, 'y': 0.14},
        {'kind': 'extinguisher', 'label': '', 'x': 0.4, 'y': 0.4},
        {'kind': 'extinguisher', 'label': '', 'x': 0.72, 'y': 0.66},
        {'kind': 'exit', 'label': 'Portail', 'x': 0.03, 'y': 0.48},
        {'kind': 'helipad', 'label': 'Plus récent que l’application', 'x': 0.5, 'y': 0.5},
      ],
      'can': {'manage': false, 'edit': true},
    };

/// Page d'un site ; [lead] : vue d'un responsable.
Map<String, dynamic> boardJson({bool lead = true, String id = 's1', String name = 'Champ d’El Borma', String? emergency}) => {
      'site': siteDetailJson(id: id, name: name),
      'emergencyId': emergency,
      'weather': {'now': {'temp': 17.6}, 'today': {'level': 2}},
      'incidents': {
        'open': 3, 'critical': 1, 'toValidate': 1, 'month': 4,
        'items': [
          {'id': 'i1', 'reference': 'INC-2026-0131', 'title': 'Fuite d’huile sur la pompe P-102', 'severity': 'critical', 'status': 'submitted', 'occurredAt': '2026-12-28T10:00:00.000Z', 'zoneName': 'Séparation', 'place': 'Pompe P-102'},
          {'id': 'i2', 'reference': 'INC-2026-0127', 'title': 'Garde-corps descellé', 'severity': 'high', 'status': 'actions_in_progress', 'occurredAt': '2026-12-21T10:00:00.000Z', 'zoneName': 'Bacs de stockage', 'place': ''},
        ],
      },
      'actions': lead
          ? {'open': 4, 'late': 2, 'items': [{'id': 'a1', 'title': 'Remplacer la garniture', 'dueDate': '2026-12-27T00:00:00.000Z', 'late': true, 'assignee': 'Karim Jlassi', 'incidentId': 'i1', 'reference': 'INC-2026-0131'}]}
          : null,
      'permits': {
        'active': 1, 'waiting': 1, 'overdue': 0,
        'items': [{'id': 'p1', 'reference': 'PT-2026-0009', 'title': 'Soudure du support', 'type': 'hot_work', 'status': 'active', 'overdue': false, 'place': 'Rack R-4', 'zoneName': 'Séparation', 'startAt': '2026-12-30T07:00:00.000Z', 'endAt': '2026-12-30T13:00:00.000Z'}],
      },
      'inspections': {'planned': 1, 'late': 0, 'items': [{'id': 'v1', 'title': 'Tournée des extincteurs', 'dueDate': '2027-01-04T00:00:00.000Z', 'late': false, 'assignee': 'Sami Ben Ali'}]},
      'ppe': lead ? {'low': [{'id': 'l1', 'item': 'gloves', 'size': 'L', 'quantity': 3, 'min': 10}], 'checksDue': 0, 'lines': 6} : null,
      'people': {
        'inCharge': [{'id': 'k', 'fullName': 'Karim Jlassi', 'role': 'supervisor', 'photo': null}],
        'team': [{'id': 's', 'fullName': 'Sami Ben Ali', 'role': 'inspector', 'photo': null}],
      },
      'score': lead
          ? {
              'siteId': id, 'siteName': name,
              'current': {
                'score': 67, 'level': 'watch',
                'parts': [{'key': 'incidents', 'lost': 23, 'max': 50}, {'key': 'actions', 'lost': 10, 'max': 30}, {'key': 'inspections', 'lost': 0, 'max': 20}],
                'facts': {'critical': 1, 'high': 0, 'medium': 1, 'minor': 2, 'lateActions': 2, 'inspectionsDue': 2, 'inspectionsOnTime': 2, 'inspectionsDone': 2, 'permits': 1, 'ended': false},
              },
              'trend': [
                {'month': '2026-07', 'label': 'juil.', 'score': null, 'level': null},
                {'month': '2026-08', 'label': 'août', 'score': 54, 'level': 'poor'},
                {'month': '2026-09', 'label': 'sept.', 'score': 72, 'level': 'watch'},
                {'month': '2026-10', 'label': 'oct.', 'score': 88, 'level': 'good'},
                {'month': '2026-11', 'label': 'nov.', 'score': 91, 'level': 'good'},
                {'month': '2026-12', 'label': 'déc.', 'score': 67, 'level': 'watch'},
              ],
            }
          : null,
      'byZone': lead
          ? [
              {'zoneId': 'z3', 'name': 'Séparation', 'kind': 'process', 'total': 5, 'open': 2, 'serious': 2},
              {'zoneId': 'z2', 'name': 'Bacs de stockage', 'kind': 'tank', 'total': 2, 'open': 1, 'serious': 0},
              {'zoneId': 'z4', 'name': 'Atelier', 'kind': 'workshop', 'total': 0, 'open': 0, 'serious': 0},
              {'zoneId': null, 'name': null, 'kind': null, 'total': 9, 'open': 0, 'serious': 0},
            ]
          : [],
    };

class SiteApi extends ApiClient {
  SiteApi({this.lead = true, this.incident, this.emergency}) : super(tokens: MemoryStorage());

  final bool lead;
  Map<String, dynamic>? incident, emergency;
  bool down = false;
  final calls = <String>[];
  Uint8List image = File('test/files/plan.png').readAsBytesSync();

  @override
  Future<Map<String, String>> authHeaders() async => {};

  void _wire(String path) {
    calls.add(path);
    online.value = !down;
    if (down) throw ApiException('Serveur injoignable');
  }

  @override
  Future<Map<String, dynamic>> get(String path) async {
    _wire(path);
    if (path.endsWith('/overview')) return path.contains('s2') ? boardJson(lead: lead, id: 's2', name: 'Terminal de La Skhira') : boardJson(lead: lead, emergency: emergency == null ? null : 'e1');
    if (path.startsWith('/sites/')) return siteDetailJson();
    if (path.startsWith('/emergencies/')) return emergency!;
    return incident ?? {};
  }

  @override
  Future<List<dynamic>> getList(String path) async {
    _wire(path);
    if (!path.startsWith('/sites')) return [];
    return [
      {'id': 's1', 'name': 'Champ d’El Borma', 'kind': 'field', 'zones': zonesJson, 'hasPlan': true, 'assemblyPoint': 'Parking nord'},
      {'id': 's2', 'name': 'Terminal de La Skhira', 'kind': 'terminal', 'zones': [], 'hasPlan': false},
    ];
  }

  @override
  Future<Map<String, dynamic>> patch(String path, Object? body) async {
    _wire('PATCH $path $body');
    return incident = {...incident!, 'zoneId': (body as Map)['zoneId'], 'zoneName': [for (final z in zonesJson) if (z['id'] == body['zoneId']) z['name']].firstOrNull};
  }

  @override
  Future<Uint8List> bytes(String path) async {
    _wire(path);
    return image;
  }
}

/// Analyse qui reconnaît le site et la zone dans la note.
class HeardReports extends IncidentsRepository {
  HeardReports(super.api);
  final sent = <Map<String, dynamic>>[];

  @override
  Future<Incident> analyze(IncidentDraft d, {void Function(SubmitStep step)? onStep, Duration transcriptWait = Duration.zero, Duration aiWait = Duration.zero, Duration pollEvery = Duration.zero}) async => Incident.fromJson(incidentJson(aiDraft: {
        'status': 'done',
        'proposal': {'title': 'Fuite sur la pompe', 'description': 'Fuite au puits EB-12.', 'type': 'leak', 'place': 'Pompe P-102'},
        'suggestedSeverity': 'high', 'suggestedSiteId': 's1', 'suggestedSiteName': 'Champ d’El Borma', 'suggestedZoneId': 'z1',
      }));

  @override
  Future<Incident> send(IncidentDraft d, {List<String> aiFields = const [], void Function(SubmitStep step)? onStep, Duration transcriptWait = Duration.zero, Duration pollEvery = Duration.zero}) async {
    sent.add(d.toCreateJson());
    return Incident.fromJson(incidentJson(status: 'submitted'));
  }
}

void main() {
  tearDown(() {
    AppSettings.instance.reset();
    OfflineCache.instance.close();
  });

  Future<void> wait(WidgetTester t, [int n = 8]) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(WidgetTester t, Widget screen, {double height = 2600}) async {
    t.view
      ..physicalSize = Size(412 * 2, height * 2)
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: SafeLensTheme.light, home: screen));
    await wait(t);
  }

  Widget page(SiteApi api, {Role role = Role.supervisor, Set<String> sites = const {'s1'}, ValueChanged<String>? onEmergency}) =>
      SiteScreen(repository: SiteBoardRepository(api), incidents: IncidentsRepository(api), user: person(role: role, sites: sites), onEmergency: onEmergency, showMap: false);

  test('plan : place des zones et des repères, ce que l’application ne connaît pas est ignoré', () {
    final p = SitePlan.parse(siteDetailJson())!;
    expect(p.version, 'ab12');
    expect(p.zones.map((z) => z.name), ['Puits EB-12', 'Bacs de stockage', 'Séparation', 'Atelier']); // « Base vie » n'est pas placée
    expect(p.markers.map((m) => m.kind), [MarkerKind.assembly, MarkerKind.extinguisher, MarkerKind.extinguisher, MarkerKind.exit]);
    expect(SitePlan.parse(siteDetailJson(plan: false)), isNull);
    // Entier dans l'écran, centré, sans déformation.
    expect(planRect(const Size(1200, 600), const Size(400, 800)), const Rect.fromLTWH(0, 300, 400, 200));
    expect(planRect(const Size(600, 1200), const Size(400, 400)), const Rect.fromLTWH(100, 0, 200, 400));
  });

  test('brouillon : la zone suit le site, et l’enlever part aussi au serveur', () {
    final d = IncidentDraft(clientUuid: 'u')..siteId = 's1';
    expect(d.toFieldsJson().containsKey('zoneId'), isFalse); // un serveur plus ancien n'en entend pas parler
    d.zoneId = 'z1';
    expect(d.toCreateJson()['zoneId'], 'z1');
    d.zoneId = null;
    final back = IncidentDraft.fromJson(d.toJson());
    expect(back.toCreateJson().containsKey('zoneId'), isFalse);
    expect(back.toFieldsJson(), containsPair('zoneId', null));
    expect(IncidentDraft.fromJson((d..zoneId = 'z2').toJson()).zoneId, 'z2');
  });

  test('sans réseau : la zone nommée dans la note, le nom le plus précis d’abord', () {
    const zones = [SiteZone(id: 'a', name: 'Puits'), SiteZone(id: 'b', name: 'Puits EB-12'), SiteZone(id: 'c', name: 'Séparation'), SiteZone(id: 'd', name: 'الورشة')];
    expect(LocalReport.zoneIn('Fuite au puits EB 12, près de la vanne', zones)?.id, 'b');
    expect(LocalReport.zoneIn('Fuite au puits numéro 3', zones)?.id, 'a');
    expect(LocalReport.zoneIn('odeur de gaz à la separation', zones)?.id, 'c');
    expect(LocalReport.zoneIn('تسرب زيت في الورشة', zones)?.id, 'd');
    expect(LocalReport.zoneIn('Fuite sur la pompe', zones), isNull);
    const sites = [Site(id: 's1', name: 'Champ d’El Borma', kind: SiteKind.field, zones: zones)];
    expect(LocalReport.build(note: 'Fuite au puits EB-12 à El Borma', seen: const {}, photos: '', sites: sites).suggestedZoneId, 'b');
    expect(LocalReport.build(note: 'Fuite au puits EB-12', seen: const {}, photos: '', chosen: sites.first).suggestedZoneId, 'b');
  });

  test('le plan reste sur le téléphone : sans réseau il s’ouvre, et une nouvelle version remplace l’ancienne', () async {
    final dir = await Directory.systemTemp.createTemp('plan');
    addTearDown(() => dir.delete(recursive: true));
    await OfflineCache.instance.open(dir);
    final api = SiteApi(), repo = SiteBoardRepository(api);
    await repo.keep(['s1']);
    api
      ..down = true
      ..calls.clear();
    final p = (await repo.plan('s1'))!;
    expect(await repo.image(p), api.image);
    expect(api.calls, ['/sites/s1']); // l'image vient du téléphone
    await expectLater(repo.board('s1'), throwsA(isA<ApiException>())); // jamais ouverte avant la coupure

    await OfflineCache.instance.bytes('plan-s1', 'cd34', () async => Uint8List.fromList([1, 2]));
    final kept = [for (final f in Directory('${dir.path}${Platform.pathSeparator}cache').listSync()) f.uri.pathSegments.last].where((n) => n.endsWith('.bin'));
    expect(kept, ['plan-s1.cd34.bin']);
  });

  testWidgets('page du site : un responsable voit tout, la note avec ses raisons, et ouvre le plan', (t) async {
    final api = SiteApi();
    await open(t, page(api), height: 3400);
    expect(find.text('Champ d’El Borma'), findsWidgets);
    expect(find.text('dont 1 critique(s)'), findsOneWidget);
    expect(find.text('4 à faire'), findsOneWidget);
    expect(find.text('À surveiller'), findsOneWidget);
    expect(find.text('Incidents du mois : 1 grave(s), 1 moyen(s) (−23)'), findsOneWidget);
    expect(find.text('Actions correctives en retard : 2 (−10)'), findsOneWidget);
    expect(find.text('Séparation · Pompe P-102'), findsOneWidget);
    expect(find.text('5, dont 2 ouvert(s)'), findsOneWidget);
    expect(find.text('reste 3'), findsOneWidget);
    expect(find.text('Karim Jlassi'), findsOneWidget);

    await t.ensureVisible(find.byKey(const Key('open-plan')));
    await t.tap(find.byKey(const Key('open-plan')));
    await wait(t);
    expect(find.byKey(const Key('plan-image')), findsOneWidget);
    expect(find.text('Extincteur (2)'), findsOneWidget);
    expect(find.text('Puits EB-12'), findsOneWidget);
    expect(t.getRect(find.text('Parking nord').last).right, lessThan(412)); // près du bord, le nom reste entier
    // Un seul type en avant : les autres s'effacent, la zone reste lisible en dessous.
    double seen(String text) => t.widget<Opacity>(find.ancestor(of: find.text(text), matching: find.byType(Opacity)).first).opacity;
    expect(seen('Puits EB-12'), 1);
    await t.tap(find.byKey(const Key('sign-extinguisher')));
    await t.pump();
    expect(seen('Puits EB-12'), 0.25);
    await t.tap(find.byKey(const Key('sign-extinguisher')));
    await t.pump();
    // Toucher deux fois agrandit : les signes suivent exactement le dessin.
    final sign = find.descendant(of: find.byType(PlanOverlay), matching: find.byWidgetPredicate((w) => w is PlanSign && w.kind == MarkerKind.extinguisher)).first;
    final before = t.getCenter(sign);
    final at = t.getCenter(find.byKey(const Key('plan-image')));
    await t.tapAt(at);
    await t.pump(const Duration(milliseconds: 60));
    await t.tapAt(at);
    await wait(t);
    expect((t.getCenter(sign) - at).dx, closeTo((before - at).dx * 2.6, 2));
    expect(t.takeException(), isNull);
  });

  testWidgets('page du site : l’inspecteur voit ses sites, sans la note ni le stock', (t) async {
    final api = SiteApi(lead: false);
    await open(t, page(api, role: Role.inspector, sites: const {'s1', 's2'}));
    expect(find.byKey(const Key('site-score')), findsNothing);
    expect(find.text('EPI à commander'), findsNothing);
    expect(find.text('Actions en retard'), findsNothing);
    expect(find.byKey(const Key('other-sites')), findsNothing);
    await t.tap(find.byKey(const Key('tab-s2')));
    await wait(t);
    expect(api.calls, contains('/sites/s2/overview'));
    expect(find.text('Terminal de La Skhira'), findsWidgets);
  });

  testWidgets('sans site affecté : l’inspecteur sait qui s’en occupe, le responsable HSE choisit', (t) async {
    await open(t, page(SiteApi(lead: false), role: Role.inspector, sites: const {}));
    expect(find.textContaining('L’administrateur s’en occupe'), findsOneWidget);
    await open(t, SiteScreen(key: UniqueKey(), repository: SiteBoardRepository(SiteApi()), incidents: IncidentsRepository(SiteApi()), user: person(role: Role.hseManager, sites: const {}), showMap: false));
    expect(find.text('Choisir le site'), findsOneWidget);
  });

  testWidgets('signalement : la zone nommée dans la note est proposée, un appui la corrige', (t) async {
    final api = SiteApi(), repo = HeardReports(api);
    await open(t, NewIncidentScreen(repository: repo, locate: false, detector: () async => null, picker: SitePicker(), mySites: const {'s1'}), height: 1800);
    expect(find.byKey(const Key('zone-z1')), findsNothing); // pas encore de site
    await t.tap(find.byKey(const Key('add-photo')));
    await wait(t);
    await t.tap(find.text('Choisir dans la galerie'));
    await wait(t, 12);
    bool on(String z) => t.widget<ChoiceChip>(find.byKey(Key('zone-$z'))).selected;
    expect(on('z1'), isTrue);
    await t.ensureVisible(find.byKey(const Key('zone-z3')));
    await t.tap(find.byKey(const Key('zone-z3')));
    await t.pump();
    expect((on('z1'), on('z3')), (false, true));
    await t.tap(find.byKey(const Key('send')));
    await wait(t);
    expect(repo.sent.single, containsPair('zoneId', 'z3'));
    expect(repo.sent.single, containsPair('siteId', 's1'));
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('incident : le superviseur précise la zone d’un rapport déjà envoyé', (t) async {
    final api = SiteApi(incident: {...incidentJson(status: 'submitted', allowed: const []), 'siteId': 's1', 'siteName': 'Champ d’El Borma', 'canSetZone': true});
    await open(t, IncidentDetailScreen(repository: IncidentsRepository(api), incidentId: 'i1'), height: 1600);
    await t.tap(find.byKey(const Key('set-zone')));
    await wait(t);
    await t.tap(find.byKey(const Key('zone-z2')));
    await wait(t);
    expect(api.calls, contains('PATCH /incidents/i1/zone {zoneId: z2}'));
    expect(find.byKey(const Key('incident-zone')), findsOneWidget);
    expect(find.text('Changer'), findsOneWidget);
  });

  testWidgets('permis : la zone part avec la demande', (t) async {
    final api = _ZonedPermits();
    await open(t, PermitFormScreen(repository: PermitsRepository(api), sites: SitesRepository(api), mySites: const {'s1'}, showMap: false));
    await t.tap(find.byKey(const Key('type-height')));
    await wait(t);
    await t.ensureVisible(find.byKey(const Key('zone-z2')));
    await t.tap(find.byKey(const Key('zone-z2')));
    await t.enterText(find.byKey(const Key('place')), 'Bac B-3');
    await t.enterText(find.byKey(const Key('title')), 'Peinture du bac');
    await t.enterText(find.byKey(const Key('worker')), 'Ali Trabelsi');
    await t.pump();
    await t.tap(find.byKey(const Key('send-permit')));
    await wait(t);
    expect(api.calls.last.$2, containsPair('zoneId', 'z2'));
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('urgence : le plan s’ouvre depuis l’appel, le point de rassemblement en avant', (t) async {
    final api = SiteApi(emergency: emergencyJson(type: 'evacuation'));
    final center = EmergencyCenter(EmergencyRepository(api));
    addTearDown(center.dispose);
    await open(t, EmergencyScreen(center: center, id: 'e1', user: person(), locate: nowhere, showMap: false), height: 1700);
    await t.tap(find.byKey(const Key('alert-details'))); // l'alarme s'affiche d'abord
    await wait(t);
    await t.ensureVisible(find.byKey(const Key('emergency-plan')));
    await t.tap(find.byKey(const Key('emergency-plan')));
    await wait(t);
    expect(find.byKey(const Key('plan-image')), findsOneWidget);
    expect(t.widget<ChoiceChip>(find.byKey(const Key('sign-assembly'))).selected, isTrue);
    await t.pumpWidget(const SizedBox());
  });
}

class SitePicker extends ImagePicker {
  @override
  Future<XFile?> pickImage({required ImageSource source, double? maxWidth, double? maxHeight, int? imageQuality, CameraDevice preferredCameraDevice = CameraDevice.rear, bool requestFullMetadata = true}) async => XFile('test/files/portrait.jpg');
}

class _ZonedPermits extends PermitApi {
  _ZonedPermits() : super(permit: permitJson(status: 'requested'));

  @override
  Future<List<dynamic>> getList(String path) async => path.startsWith('/sites') ? [{'id': 's1', 'name': 'Champ d’El Borma', 'kind': 'field', 'zones': zonesJson}] : [];
}
