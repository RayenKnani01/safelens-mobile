import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/core/api_client.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/core/token_storage.dart';
import 'package:safelens_mobile/features/actions/actions_screen.dart';
import 'package:safelens_mobile/features/actions/corrective_action.dart';
import 'package:safelens_mobile/features/incidents/incident.dart';
import 'package:safelens_mobile/features/incidents/incidents_repository.dart';
import 'package:safelens_mobile/features/incidents/outbox.dart';
import 'package:safelens_mobile/features/notifications/app_notification.dart';

import 'incidents_test.dart' show incidentJson;

/// Dépôt dont l'envoi échoue (réseau ou refus) ou réussit, selon le scénario.
class ScriptedRepository extends IncidentsRepository {
  ScriptedRepository() : super(ApiClient(tokens: TokenStorage()));

  Object? failWith;
  final sent = <IncidentDraft>[];

  /// Relecture par le serveur avant l'envoi.
  int reviewed = 0;
  Object? reviewFails;

  @override
  Future<Incident> analyze(IncidentDraft d,
      {void Function(SubmitStep step)? onStep,
      Duration transcriptWait = Duration.zero,
      Duration aiWait = Duration.zero,
      Duration pollEvery = Duration.zero}) async {
    if (failWith != null) throw failWith!;
    if (reviewFails != null) throw reviewFails!;
    reviewed++;
    return Incident.fromJson(incidentJson(status: 'draft'));
  }

  @override
  Future<Incident> send(IncidentDraft d,
      {List<String> aiFields = const [],
      required void Function(SubmitStep step) onStep,
      Duration transcriptWait = const Duration(seconds: 45),
      Duration pollEvery = const Duration(seconds: 2)}) async {
    if (failWith != null) throw failWith!;
    sent.add(d);
    return Incident.fromJson(incidentJson(status: 'submitted', allowed: const []));
  }
}

Map<String, dynamic> actionJson({String status = 'open', bool overdue = false, List<Map<String, dynamic>> history = const []}) => {
      'id': 'a1',
      'incident': {'id': 'i1', 'reference': 'INC-2026-0007', 'title': 'Fuite vanne', 'place': 'Derrick 2', 'siteName': 'Champ d’El Borma', 'severity': 'high'},
      'title': 'Remplacer le joint',
      'description': '',
      'assignee': {'id': 'u1', 'fullName': 'Tech'},
      'createdBy': {'id': 's1', 'fullName': 'Sup'},
      'dueDate': '2027-01-10T00:00:00.000Z',
      'status': status,
      'overdue': overdue,
      'fromAi': true,
      'completionNote': '',
      'proofUrl': null,
      'history': history,
      'canComplete': status == 'open',
    };

class FakeActions extends ActionsRepository {
  FakeActions(this.items) : super(ApiClient(tokens: TokenStorage()));

  final List<CorrectiveAction> items;

  @override
  Future<List<CorrectiveAction>> mine() async => items;
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('outbox'));
  tearDown(() => tmp.deleteSync(recursive: true));

  IncidentDraft draft() {
    final photo = File('${tmp.path}/cache_photo.jpg')..writeAsBytesSync([0xFF, 0xD8, 0xFF, 1, 2]);
    return IncidentDraft(clientUuid: 'uuid-1')
      ..title = 'Fuite au bac 3'
      ..type = IncidentType.leak
      ..severity = Severity.high
      ..lat = 31.7
      ..lng = 9.25
      ..photoPaths.add(photo.path);
  }

  test('a draft survives a round trip to JSON', () {
    final d = draft()..uploaded['x'] = 'm1'..incidentId = 'i9';
    final back = IncidentDraft.fromJson(d.toJson());
    expect(back.title, 'Fuite au bac 3');
    expect(back.type, IncidentType.leak);
    expect(back.severity, Severity.high);
    expect(back.lat, 31.7);
    expect(back.photoPaths, d.photoPaths);
    expect(back.uploaded, {'x': 'm1'});
    expect(back.incidentId, 'i9');
    expect(back.occurredAt.difference(d.occurredAt).inSeconds, 0);
  });

  test('keeps reports while offline, with copies of their photos, and sends them when the network is back', () async {
    final repo = ScriptedRepository()..failWith = ApiException('Serveur injoignable');
    final outbox = Outbox(repo, baseDir: () async => tmp);
    await outbox.add(draft(), aiFields: const ['title']);
    expect(outbox.pending, 1);
    final copied = outbox.entries.first.draft.photoPaths.first;
    expect(copied, contains('outbox'));
    expect(File(copied).existsSync(), isTrue);

    expect(await outbox.flush(), isEmpty); // toujours hors ligne
    expect(outbox.pending, 1);
    expect(outbox.entries.first.lastError, isNull);

    // Redémarrage de l'application : la file est relue sur le disque.
    final again = Outbox(repo, baseDir: () async => tmp);
    await again.load();
    expect(again.pending, 1);
    expect(again.entries.first.aiFields, ['title']);

    repo.failWith = null;
    final sent = await again.flush();
    expect(sent.single.reference, 'INC-2026-0009');
    expect(again.pending, 0);
    expect(repo.reviewed, 1); // le superviseur aura la transcription et les dangers repérés
    expect(repo.sent.single.title, 'Fuite au bac 3');
    expect(File(copied).existsSync(), isFalse); // copies supprimées après envoi
  });

  test('sends the report even if the server cannot review it', () async {
    final repo = ScriptedRepository()..reviewFails = ApiException('Service arrêté', statusCode: 503);
    final outbox = Outbox(repo, baseDir: () async => tmp);
    await outbox.add(draft());
    expect(await outbox.flush(), hasLength(1));
    expect(outbox.pending, 0);
  });

  test('a server refusal is shown to the inspector instead of retried silently', () async {
    final repo = ScriptedRepository()..failWith = ApiException('Un titre est obligatoire', statusCode: 400);
    final outbox = Outbox(repo, baseDir: () async => tmp);
    await outbox.add(draft());
    await outbox.flush();
    expect(outbox.pending, 1);
    expect(outbox.entries.first.lastError, 'Un titre est obligatoire');
  });

  test('parses actions and notifications', () {
    final a = CorrectiveAction.fromJson(actionJson(history: [
      {'at': '2027-01-01T00:00:00Z', 'by': null, 'event': 'rejected', 'comment': 'Photo floue'},
    ]));
    expect(a.incidentReference, 'INC-2026-0007');
    expect(a.rejectedComment, 'Photo floue');
    expect(CorrectiveAction.fromJson(actionJson(overdue: true)).statusLabel, 'En retard');
    final n = AppNotification.fromJson({
      'id': 'n1', 'kind': 'action_assigned', 'title': 'Action à réaliser', 'body': 'INC', 'incidentId': 'i1', 'actionId': 'a1',
      'read': false, 'createdAt': DateTime.now().toUtc().toIso8601String(),
    });
    expect(n.read, isFalse);
    expect(timeAgo(n.createdAt), 'à l’instant');
  });

  testWidgets('lists my actions, late ones first, and asks for a photo proof before completing', (t) async {
    final late = CorrectiveAction.fromJson({...actionJson(overdue: true), 'id': 'late', 'title': 'Baliser la zone'});
    final ok = CorrectiveAction.fromJson(actionJson(status: 'done'));
    await t.pumpWidget(MaterialApp(theme: SafeLensTheme.light, home: Scaffold(body: ActionsScreen(repository: FakeActions([ok, late])))));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('1 action à réaliser'), findsOneWidget);
    final first = t.getTopLeft(find.byKey(const Key('action-late'))).dy;
    final second = t.getTopLeft(find.byKey(const Key('action-a1'))).dy;
    expect(first, lessThan(second));
    expect(find.text('En retard'), findsOneWidget);

    await t.tap(find.byKey(const Key('action-late')));
    await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 3));
    expect(find.byKey(const Key('proof-photo')), findsOneWidget);
    await t.scrollUntilVisible(find.byKey(const Key('complete-action')), 200,
        scrollable: find.descendant(of: find.byType(ActionDetailScreen), matching: find.byType(Scrollable)).first);
    expect(find.text('Ajoutez une photo preuve'), findsOneWidget);
  });
}
