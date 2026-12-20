import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/core/api_client.dart';
import 'package:safelens_mobile/core/token_storage.dart';
import 'package:safelens_mobile/features/incidents/incident.dart';
import 'package:safelens_mobile/features/incidents/incidents_repository.dart';

Map<String, dynamic> incidentJson({
  String status = 'draft',
  List<Map<String, dynamic>> media = const [],
  List<String> allowed = const ['submitted'],
  String description = '',
  Map<String, dynamic>? aiDraft,
}) =>
    {
      'id': 'i1',
      'reference': 'INC-2026-0009',
      'title': 'Fuite pompe',
      'description': description,
      'type': 'near_miss',
      'severity': 'critical',
      'status': status,
      'location': {'lat': 34.7, 'lng': 10.7},
      'place': 'Zone B',
      'occurredAt': '2026-12-20T10:00:00.000Z',
      'media': media,
      'history': [
        {'at': '2026-12-20T10:00:00.000Z', 'by': {'id': 'u', 'fullName': 'Insp'}, 'from': null, 'to': 'draft'},
        if (status == 'returned')
          {'at': '2026-12-20T11:00:00.000Z', 'by': {'id': 's', 'fullName': 'Sup'}, 'from': 'submitted', 'to': 'returned', 'comment': 'Ajouter une photo'},
      ],
      'allowedTransitions': [for (final a in allowed) {'to': a, 'commentRequired': false}],
      'canEdit': status == 'draft' || status == 'returned',
      if (aiDraft != null) 'aiDraft': aiDraft,
    };

/// Faux client : enregistre les appels, renvoie des réponses scénarisées.
class FakeApi extends ApiClient {
  FakeApi() : super(tokens: TokenStorage());

  final calls = <String>[];
  String transcriptStatus = 'pending';
  int pollsBeforeDone = 1;
  String? failOnUploadOf;
  String description = '';
  String status = 'draft';
  List<String> aiStatuses = []; // statut renvoyé à chaque lecture après la demande IA
  bool aiRequested = false;
  bool aiFails = false;
  Map<String, dynamic>? accepted;

  Map<String, dynamic>? get _aiDraft {
    if (!aiRequested) return {'status': 'none'};
    final st = aiStatuses.length > 1 ? aiStatuses.removeAt(0) : aiStatuses.first;
    return {
      'status': st,
      'detectionRan': true,
      'detections': [{'mediaId': 'p1', 'label': 'no_helmet', 'confidence': 0.8, 'box': [0, 0, 1, 1]}],
      'proposal': st == 'done'
          ? {'title': 'Ouvrier sans casque', 'description': 'Proposé', 'type': 'ppe', 'probability': 3, 'consequence': 4,
             'hazards': ['Chute d’objets'], 'actions': ['Porter le casque'], 'questions': ['Y a-t-il un blessé ?']}
          : null,
      'suggestedSeverity': st == 'done' ? 'high' : null,
      'riskScore': 12,
      'riskReason': 'Probabilité 3 × conséquence 4 = 12',
      'accepted': accepted != null,
    };
  }

  List<Map<String, dynamic>> get _media => [
        {'id': 'm1', 'kind': 'audio', 'url': '/incidents/i1/media/m1',
         'transcript': {'status': transcriptStatus, 'text': transcriptStatus == 'done' ? 'fuite sur la vanne' : ''}},
      ];

  @override
  Future<Map<String, dynamic>> post(String path, Object? body) async {
    calls.add('POST $path');
    if (path.endsWith('/transitions')) status = (body as Map)['to'] as String;
    if (path.endsWith('/ai-draft')) {
      if (aiFails) throw ApiException('Service IA indisponible', statusCode: 503);
      aiRequested = true;
    }
    if (path.endsWith('/ai-draft/accept')) accepted = Map<String, dynamic>.from(body as Map);
    return incidentJson(status: status, description: description);
  }

  @override
  Future<Map<String, dynamic>> get(String path) async {
    calls.add('GET $path');
    if (pollsBeforeDone-- <= 0 && transcriptStatus == 'pending') transcriptStatus = 'done';
    return incidentJson(status: status, media: _media, description: description, aiDraft: _aiDraft);
  }

  @override
  Future<Map<String, dynamic>> patch(String path, Object? body) async {
    calls.add('PATCH $path');
    description = (body as Map)['description'] as String;
    return incidentJson(status: status, description: description);
  }

  @override
  Future<Map<String, dynamic>> upload(String path, String filePath, {required String filename, required String contentType}) async {
    calls.add('UPLOAD $filename $contentType');
    if (failOnUploadOf == filePath) throw ApiException('Réseau coupé');
    return {'id': 'm'};
  }
}

IncidentDraft draft({String description = ''}) => IncidentDraft(clientUuid: '3f1c2b9e-8a4d-4c6f-9b2a-1d2e3f4a5b6c')
  ..title = ' Fuite pompe '
  ..description = description
  ..type = IncidentType.leak
  ..severity = Severity.high
  ..photoPaths.addAll(['/tmp/a.jpg', '/tmp/b.png'])
  ..audioPath = '/tmp/note.m4a';

void main() {
  test('parses an incident with media, transcript and return comment', () {
    final i = Incident.fromJson(incidentJson(status: 'returned', media: [
      {'id': 'p', 'kind': 'photo', 'url': '/x', 'transcript': {'status': 'none', 'text': ''}},
      {'id': 'a', 'kind': 'audio', 'url': '/y', 'transcript': {'status': 'done', 'text': 'bonjour'}},
    ]));
    expect(i.type, IncidentType.nearMiss);
    expect(i.severity, Severity.critical);
    expect(i.status, IncidentStatus.returned);
    expect(i.status.label, 'À corriger');
    expect(i.photos.single.id, 'p');
    expect(i.audios.single.transcriptText, 'bonjour');
    expect(i.returnComment, 'Ajouter une photo');
    expect(i.lat, 34.7);
    expect(IncidentStatusX.parse('actions_in_progress'), IncidentStatus.actionsInProgress);
  });

  test('draft JSON trims text, includes location only when known', () {
    final d = draft();
    expect(d.toJson()['title'], 'Fuite pompe');
    expect(d.toJson().containsKey('location'), isFalse);
    expect(d.toJson()['type'], 'leak');
    d.lat = 1;
    d.lng = 2;
    expect(d.toJson()['location'], {'lat': 1.0, 'lng': 2.0});
  });

  test('submit creates, uploads, waits for the transcript, fills the description, sends', () async {
    final api = FakeApi();
    final steps = <SubmitStep>[];
    final d = draft();
    final result = await IncidentsRepository(api).submit(d, onStep: steps.add);

    expect(result.status, IncidentStatus.submitted);
    expect(api.calls.where((c) => c.startsWith('UPLOAD')).toList(),
        ['UPLOAD a.jpg image/jpeg', 'UPLOAD b.png image/png', 'UPLOAD note.m4a audio/mp4']);
    expect(api.calls, contains('PATCH /incidents/i1'));
    expect(d.description, 'fuite sur la vanne');
    expect(steps, [SubmitStep.creating, SubmitStep.uploadingPhotos, SubmitStep.uploadingAudio,
      SubmitStep.transcribing, SubmitStep.sending, SubmitStep.done]);
  });

  test('keeps a typed description (never overwritten by the transcript)', () async {
    final api = FakeApi();
    final d = draft(description: 'Écrit à la main');
    await IncidentsRepository(api).submit(d, onStep: (_) {});
    expect(api.calls.any((c) => c.startsWith('PATCH')), isFalse);
    expect(d.description, 'Écrit à la main');
  });

  test('prepare asks the AI and waits until the draft is ready', () async {
    final api = FakeApi()..aiStatuses = ['pending', 'pending', 'done'];
    final steps = <SubmitStep>[];
    final i = await IncidentsRepository(api).prepare(draft(), onStep: steps.add, pollEvery: Duration.zero);
    expect(steps.last, SubmitStep.analyzing);
    expect(api.calls, contains('POST /incidents/i1/ai-draft'));
    expect(i.aiDraft.isReady, isTrue);
    expect(i.aiDraft.title, 'Ouvrier sans casque');
    expect(i.aiDraft.suggestedSeverity, Severity.high);
    expect(i.aiDraft.questions, ['Y a-t-il un blessé ?']);
    expect(i.aiDraft.detectionSummary, ['Sans casque']);
  });

  test('finalize sends only what the inspector accepted, then submits', () async {
    final api = FakeApi()..aiStatuses = ['done'];
    final repo = IncidentsRepository(api);
    final d = draft();
    final i = await repo.prepare(d, onStep: (_) {}, pollEvery: Duration.zero);
    final sent = await repo.finalize(i, d, onStep: (_) {},
        accepted: const AcceptedFields(title: 'Titre corrigé', description: 'Desc', type: IncidentType.ppe, severity: Severity.critical));
    expect(api.accepted, {'title': 'Titre corrigé', 'description': 'Desc', 'type': 'ppe', 'severity': 'critical'});
    expect(api.calls.indexOf('POST /incidents/i1/ai-draft/accept'), lessThan(api.calls.indexOf('POST /incidents/i1/transitions')));
    expect(sent.status, IncidentStatus.submitted);
    expect(api.calls.any((c) => c.startsWith('PATCH')), isFalse); // pas d'écrasement par la transcription
  });

  test('when the AI is down, prepare continues and the draft is not ready', () async {
    final api = FakeApi()..aiFails = true;
    final i = await IncidentsRepository(api).prepare(draft(), onStep: (_) {}, pollEvery: Duration.zero);
    expect(i.aiDraft.isReady, isFalse);
    final sent = await IncidentsRepository(api).finalize(i, draft(), onStep: (_) {});
    expect(sent.status, IncidentStatus.submitted);
  });

  test('sends without text when transcription is unavailable', () async {
    final api = FakeApi()..transcriptStatus = 'unavailable';
    final r = await IncidentsRepository(api).submit(draft(), onStep: (_) {});
    expect(r.status, IncidentStatus.submitted);
    expect(api.calls.any((c) => c.startsWith('PATCH')), isFalse);
  });

  test('a retry after a failed upload does not resend files already sent', () async {
    final api = FakeApi()..failOnUploadOf = '/tmp/b.png';
    final repo = IncidentsRepository(api);
    final d = draft(description: 'x');
    final uploaded = <String>{};
    await expectLater(repo.submit(d, onStep: (_) {}, uploaded: uploaded), throwsA(isA<ApiException>()));
    expect(uploaded, {'/tmp/a.jpg'});

    api.failOnUploadOf = null;
    api.calls.clear();
    await repo.submit(d, onStep: (_) {}, uploaded: uploaded);
    expect(api.calls.where((c) => c.startsWith('UPLOAD')).toList(), ['UPLOAD b.png image/png', 'UPLOAD note.m4a audio/mp4']);
  });
}
