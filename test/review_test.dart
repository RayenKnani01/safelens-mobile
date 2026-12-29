import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/core/api_client.dart';
import 'package:safelens_mobile/core/i18n.dart';
import 'package:safelens_mobile/core/photo_view.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/core/token_storage.dart';
import 'package:safelens_mobile/features/actions/actions_screen.dart';
import 'package:safelens_mobile/features/actions/corrective_action.dart';
import 'package:safelens_mobile/features/auth/auth_controller.dart';
import 'package:safelens_mobile/features/auth/user.dart';
import 'package:safelens_mobile/features/home/home_screen.dart';
import 'package:safelens_mobile/features/incidents/incident.dart';
import 'package:safelens_mobile/features/incidents/incident_detail_screen.dart';
import 'package:safelens_mobile/features/incidents/incidents_repository.dart';
import 'package:safelens_mobile/features/incidents/outbox.dart';
import 'package:safelens_mobile/features/incidents/review.dart';
import 'package:safelens_mobile/features/inspections/inspections_screen.dart';

import 'emergency_test.dart' show person;
import 'extensions_test.dart' show inspectionJson;
import 'incidents_test.dart' show incidentJson;
import 'outbox_actions_test.dart' show actionJson;

const people = [
  {'id': 'z', 'fullName': 'Zied Autre-Site', 'role': 'supervisor', 'siteIds': ['s9']},
  {'id': 'sami', 'fullName': 'Sami Ben Ali', 'role': 'inspector', 'siteIds': ['s1']},
  {'id': 'h', 'fullName': 'Hela Mansour', 'role': 'hse_manager', 'siteIds': []},
];

/// Serveur simulé, avec les mêmes règles que le vrai : qui décide, et quand un commentaire est obligatoire.
class ReviewApi extends ApiClient {
  ReviewApi({this.status = 'submitted', this.hse = false, this.actions = const [], this.notes = const []}) : super(tokens: TokenStorage());

  String status;
  final bool hse;
  List<Map<String, dynamic>> actions;
  final List<Map<String, dynamic>> notes;
  final posts = <(String, Object?)>[];
  final asked = <String>[];
  String? refuse;

  List<Map<String, dynamic>> get _allowed => switch (status) {
        'submitted' => [{'to': 'approved', 'commentRequired': false}, {'to': 'returned', 'commentRequired': true}],
        'approved' => [{'to': 'actions_in_progress', 'commentRequired': false}],
        'actions_in_progress' => [{'to': 'verification', 'commentRequired': false}],
        'verification' when hse => [{'to': 'closed', 'commentRequired': false}, {'to': 'actions_in_progress', 'commentRequired': true}],
        _ => [],
      };

  Map<String, dynamic> incident([String id = 'i1', Map<String, dynamic> more = const {}]) => {
        ...incidentJson(status: status, description: 'De l’huile s’écoule sous la pompe.'),
        'id': id,
        'title': 'Fuite d’huile sous la pompe 3',
        'severity': 'high',
        'type': 'leak',
        'siteId': 's1',
        'siteName': 'El Borma',
        'reporter': {'id': 'sami', 'fullName': 'Sami Ben Ali'},
        'allowedTransitions': _allowed,
        'aiDraft': {'status': 'done', 'proposal': {'title': 't', 'description': 'd', 'type': 'leak', 'actions': ['Baliser la zone', 'Remplacer le joint de la pompe 3'], 'questions': [], 'hazards': []}},
        ...more,
      };

  @override
  Future<Map<String, String>> authHeaders() async => {};

  @override
  Future<Map<String, dynamic>> get(String path) async {
    asked.add(path);
    if (path.startsWith('/notifications')) return {'items': notes, 'unread': notes.length};
    if (path.startsWith('/incidents?')) {
      return {'total': 7, 'items': [incident('i1', {'severity': 'medium', 'title': 'Câble dénudé'}), incident('i2', {'severity': 'critical'})]};
    }
    if (path.startsWith('/incidents/')) return incident();
    if (path.startsWith('/actions/')) return actions.first;
    if (path.startsWith('/inspections/')) return {...inspectionJson(status: 'done'), 'canComplete': false};
    return {'items': [], 'unread': 0};
  }

  @override
  Future<List<dynamic>> getList(String path) async => path.endsWith('/actions') ? actions : path == '/users/assignees' ? people : [];

  @override
  Future<Map<String, dynamic>> post(String path, Object? body) async {
    if (refuse != null) throw ApiException(refuse!, statusCode: 400);
    posts.add((path, body));
    if (path.endsWith('/transitions') || path.endsWith('/transition')) {
      status = (body as Map)['to'] as String;
      return incident();
    }
    if (path == '/incidents/i1/actions') {
      status = 'actions_in_progress';
      final a = {...actionJson(), 'title': (body as Map)['title'], 'assignee': {'id': 'sami', 'fullName': 'Sami Ben Ali'}, 'canComplete': false};
      actions = [a];
      return a;
    }
    if (path.endsWith('/verify')) return {...actions.first, 'status': (body as Map)['accepted'] == true ? 'verified' : 'open'};
    return {};
  }
}

Map<String, dynamic> doneAction({bool canVerify = true}) => {
      ...actionJson(status: 'done'),
      'assignee': {'id': 'sami', 'fullName': 'Sami Ben Ali'},
      'proofUrl': '/actions/a1/proof',
      'completionNote': 'Joint remplacé, zone nettoyée',
      'canVerify': canVerify,
      'canComplete': false,
    };

Map<String, dynamic> noteJson(String id, String kind, String title, {String? target, String? incident, String? action}) => {
      'id': id, 'kind': kind, 'title': title, 'body': '', 'targetId': target, 'incidentId': incident, 'actionId': action, 'read': false,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    };

/// Sans fichier : lire le disque ne finit jamais avec l'horloge simulée des tests.
class _NoOutbox extends Outbox {
  _NoOutbox(super.repository);
  @override
  Future<List<Incident>> flush() async => [];
}

void main() {
  tearDown(() {
    AppSettings.instance.reset();
    SafeLensColors.dark = false;
  });

  Future<void> wait(WidgetTester t, [int n = 6]) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> show(WidgetTester t, Widget w) async {
    t.view
      ..physicalSize = const Size(390, 1500)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: SafeLensTheme.light, home: w));
    await wait(t);
  }

  Future<void> tap(WidgetTester t, String key) async {
    await t.ensureVisible(find.byKey(Key(key)));
    await t.pump();
    await t.tap(find.byKey(Key(key)));
    await wait(t);
  }

  Finder k(String key) => find.byKey(Key(key));

  for (final os in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('${os.name} : valider un rapport puis assigner l’action à quelqu’un du site', (t) async {
      final api = ReviewApi();
      await show(t, IncidentDetailScreen(repository: IncidentsRepository(api), incidentId: 'i1'));
      expect(k('actions-card'), findsNothing); // pas avant la validation
      await tap(t, 'decide-approved');
      expect(api.status, 'approved');
      expect(find.text('Rapport validé. Assignez maintenant une action.'), findsOneWidget);
      expect(find.text('Aucune action assignée.'), findsOneWidget);
      await tap(t, 'decide-actionsInProgress'); // la première action fait avancer le rapport
      expect(api.status, 'approved');
      expect(t.widget<Text>(find.descendant(of: k('idea-0'), matching: find.byType(Text))).data, 'Baliser la zone');
      expect(find.text('Sami Ben Ali'), findsWidgets); // le déclarant est proposé
      expect(find.text('Zied Autre-Site (autre site)'), findsNothing);
      await tap(t, 'idea-1');
      await tap(t, 'due-3');
      await tap(t, 'action-send');
      final (path, body) = api.posts.last;
      expect(path, '/incidents/i1/actions');
      expect(body, containsPair('title', 'Remplacer le joint de la pompe 3'));
      expect(body, containsPair('assigneeId', 'sami'));
      expect(body, containsPair('fromAi', true));
      final due = DateTime.parse((body as Map)['dueDate'] as String).toLocal(), wanted = DateTime.now().add(const Duration(days: 3));
      expect((due.year, due.month, due.day), (wanted.year, wanted.month, wanted.day));
      expect(k('incident-action-a1'), findsOneWidget);
      expect(k('add-action'), findsOneWidget); // on peut en ajouter une deuxième
      expect(k('decide-verification'), findsNothing); // l'action n'est pas encore faite
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    }, variant: TargetPlatformVariant.only(os));
  }

  testWidgets('renvoyer un rapport demande d’expliquer ; un refus du serveur reste affiché', (t) async {
    final api = ReviewApi();
    await show(t, IncidentDetailScreen(repository: IncidentsRepository(api), incidentId: 'i1'));
    await tap(t, 'decide-returned');
    await tap(t, 'sheet-send');
    expect(api.posts, isEmpty); // sans explication, rien ne part
    await tap(t, 'quick-Préciser le lieu');
    api.refuse = 'Ce rapport a déjà été traité';
    await tap(t, 'sheet-send');
    expect(find.text('Ce rapport a déjà été traité'), findsOneWidget);
    api.refuse = null;
    await tap(t, 'sheet-send');
    expect(api.posts.single.$2, {'to': 'returned', 'comment': 'Préciser le lieu'});
    expect(k('decide-returned'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('responsable HSE : clôturer, ou rouvrir en disant pourquoi ; le déclarant n’a aucun bouton', (t) async {
    final api = ReviewApi(status: 'verification', hse: true, actions: [{...doneAction(canVerify: false), 'status': 'verified'}]);
    await show(t, IncidentDetailScreen(repository: IncidentsRepository(api), incidentId: 'i1'));
    expect(find.text('Rouvrir'), findsOneWidget);
    await tap(t, 'decide-closed');
    await tap(t, 'sheet-send'); // la remarque est facultative
    expect((api.posts.single.$2 as Map)['to'], 'closed');
    expect(find.text('Incident clôturé'), findsOneWidget);
    expect(k('add-action'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await show(t, IncidentDetailScreen(key: UniqueKey(), repository: IncidentsRepository(ReviewApi(status: 'verification')), incidentId: 'i1'));
    expect(find.byType(DecisionBar), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('juger la preuve : photo et remarque, accepter ou faire refaire', (t) async {
    final api = ReviewApi(status: 'actions_in_progress', actions: [doneAction()]);
    final repo = ActionsRepository(api);
    ActionDetailScreen screen(Map<String, dynamic> a) => ActionDetailScreen(key: UniqueKey(), repository: repo, action: CorrectiveAction.fromJson(a));
    Future<void> open(Map<String, dynamic> a) async {
      await show(t, Scaffold(key: UniqueKey()));
      Navigator.push(t.element(find.byType(Scaffold)), MaterialPageRoute<bool>(builder: (_) => screen(a))).ignore();
      await wait(t);
    }

    await open(doneAction());
    expect(k('proof'), findsOneWidget);
    expect(find.text('Sami Ben Ali : « Joint remplacé, zone nettoyée »'), findsOneWidget);
    await tap(t, 'proof'); // en grand, pour juger les détails
    expect(find.byType(PhotoView), findsOneWidget);
    await t.fling(find.byType(PhotoView), const Offset(0, 300), 1200);
    await wait(t);
    expect(find.byType(PhotoView), findsNothing);
    await tap(t, 'reject-action');
    await tap(t, 'quick-Travail incomplet');
    await tap(t, 'sheet-send');
    expect(api.posts.last, isA<(String, Object?)>().having((p) => p.$1, 'chemin', '/actions/a1/verify').having((p) => p.$2, 'corps', {'accepted': false, 'comment': 'Travail incomplet'}));
    expect(find.byType(ActionDetailScreen), findsNothing); // jugée : l'écran se ferme
    await open(doneAction());
    await tap(t, 'verify-action');
    expect(api.posts.last.$2, {'accepted': true});
    // Une action ouverte confiée à quelqu'un d'autre n'est ni terminée ni validée.
    await open({...actionJson(), 'canComplete': false});
    expect(find.text('Tech doit encore la réaliser.'), findsOneWidget);
    expect(find.text('Action validée par le superviseur. Merci !'), findsNothing);
    expect(k('verify-action'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('accueil : « Rapports à traiter » pour ceux qui décident, les plus graves d’abord', (t) async {
    final api = ReviewApi();
    Widget home(Role r) => HomeScreen(key: UniqueKey(), auth: AuthController(api)..user = person(role: r), repository: IncidentsRepository(api), syncEvery: const Duration(days: 1));
    await show(t, home(Role.inspector));
    expect(k('tile-review'), findsNothing);
    await show(t, home(Role.supervisor));
    expect(find.descendant(of: k('tile-review'), matching: find.text('7')), findsOneWidget);
    expect(api.asked.where((p) => p.startsWith('/incidents?status')).last, '/incidents?status=submitted,approved&mySites=true&limit=1');
    await tap(t, 'tile-review');
    expect(t.getTopLeft(k('review-i2')).dy, lessThan(t.getTopLeft(k('review-i1')).dy));
    await tap(t, 'review-i2');
    expect(find.byType(DecisionBar), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iPhone : toucher une bannière ouvre ce dont elle parle, et l’icône porte le nombre de non lues', (t) async {
    final badges = <int>[];
    const channel = MethodChannel('safelens/device');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
      if (c.method == 'badge') badges.add((c.arguments as Map)['count'] as int);
      return true;
    });
    final api = ReviewApi(status: 'actions_in_progress', actions: [doneAction()], notes: [
      noteJson('n1', 'inspection_done', 'Inspection rendue : Port des EPI', target: 'i1'),
      noteJson('n2', 'action_done', 'Action réalisée', incident: 'i1', action: 'a1'),
      noteJson('n3', 'inspection_assigned', '4 inspections à faire'),
    ]);
    await show(t, HomeScreen(auth: AuthController(api)..user = person(role: Role.supervisor), repository: IncidentsRepository(api), outbox: _NoOutbox(IncidentsRepository(api)), syncEvery: const Duration(days: 1)));
    expect(badges.last, 3);
    Future<void> banner(String id) async {
      await t.binding.defaultBinaryMessenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(MethodCall('alertTapped', id)), (_) {});
      await wait(t);
    }

    await banner('n1');
    expect(find.byType(InspectionFormScreen), findsOneWidget);
    expect(find.text('Score 50 % · 1 écart(s)'), findsOneWidget);
    expect(k('send-inspection'), findsNothing);
    await banner('n2'); // l'écran précédent se ferme d'abord
    expect(find.byType(InspectionFormScreen), findsNothing);
    expect(k('verify-action'), findsOneWidget);
    await banner('n3');
    expect(find.byType(InspectionsScreen), findsOneWidget);
    await banner('effacée'); // plus dans la liste : l'onglet Alertes
    expect(find.byType(InspectionsScreen), findsNothing);
    expect(find.text('4 inspections à faire'), findsOneWidget);
    expect(api.posts.map((p) => p.$1), containsAll(['/notifications/n1/read', '/notifications/n2/read']));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    expect(badges.last, 0); // déconnecté
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
