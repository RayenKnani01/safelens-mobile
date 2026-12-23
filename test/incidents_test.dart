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
  int transcriptionBusy = 0; // fois où le serveur répond « transcription encore en cours »
  Map<String, dynamic>? accepted;
  Map<String, dynamic>? patched;
  int created = 0;
  int uploads = 0;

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
    if (path == '/incidents') created++;
    if (path.endsWith('/transitions')) status = (body as Map)['to'] as String;
    if (path.endsWith('/ai-draft')) {
      if (aiFails) throw ApiException('Service IA indisponible', statusCode: 503);
      if (transcriptionBusy > 0) {
        transcriptionBusy--;
        throw ApiException('La transcription de la note vocale est encore en cours : réessayez', statusCode: 400);
      }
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
    patched = Map<String, dynamic>.from(body as Map);
    description = (patched!['description'] as String?) ?? description;
    return incidentJson(status: status, description: description);
  }

  @override
  Future<Map<String, dynamic>> upload(String path, String filePath,
      {required String filename, required String contentType, Map<String, String> fields = const {}}) async {
    calls.add('UPLOAD $filename $contentType${fields.isEmpty ? '' : ' $fields'}');
    if (failOnUploadOf == filePath) throw ApiException('Réseau coupé');
    return {'id': 'm${++uploads}'};
  }

  @override
  Future<Map<String, dynamic>> delete(String path) async {
    calls.add('DELETE $path');
    return {};
  }
}

IncidentDraft draft({String description = ''}) => IncidentDraft(clientUuid: '3f1c2b9e-8a4d-4c6f-9b2a-1d2e3f4a5b6c')
  ..title = ' Fuite pompe '
  ..description = description
  ..type = IncidentType.leak
  ..severity = Severity.high
  ..photoPaths.addAll(['/tmp/a.jpg', '/tmp/b.png'])
  ..audioPath = '/tmp/note.m4a';

const fast = Duration.zero;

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

  test('an untitled draft gets a readable title', () {
    final i = Incident.fromJson({...incidentJson(), 'title': ''});
    expect(i.title, 'Brouillon sans titre');
  });

  test('creation JSON holds only what is known; final JSON fills defaults', () {
    final d = IncidentDraft(clientUuid: 'u');
    expect(d.toCreateJson().keys, containsAll(['clientUuid', 'occurredAt']));
    expect(d.toCreateJson().containsKey('title'), isFalse);
    expect(d.toCreateJson().containsKey('type'), isFalse);
    expect(d.toFieldsJson(), containsPair('type', 'other'));
    expect(d.toFieldsJson(), containsPair('severity', 'medium'));
    d
      ..title = ' Fuite '
      ..lat = 1
      ..lng = 2;
    expect(d.toCreateJson()['title'], 'Fuite');
    expect(d.toCreateJson()['location'], {'lat': 1.0, 'lng': 2.0});
    expect(d.toFieldsJson()['location'], {'lat': 1.0, 'lng': 2.0}); // position arrivée après la création
  });

  test('analyze creates the draft, uploads, waits for the transcript and the AI', () async {
    final api = FakeApi()..aiStatuses = ['pending', 'pending', 'done'];
    final steps = <SubmitStep>[];
    final d = draft();
    final i = await IncidentsRepository(api).analyze(d, onStep: steps.add, pollEvery: fast);
    expect(d.incidentId, 'i1');
    expect(api.calls.where((c) => c.startsWith('UPLOAD')).toList(),
        ['UPLOAD a.jpg image/jpeg', 'UPLOAD b.png image/png', 'UPLOAD note.m4a audio/mp4 {language: fr}']);
    expect(steps, [SubmitStep.creating, SubmitStep.uploadingPhotos, SubmitStep.uploadingPhotos,
      SubmitStep.uploadingAudio, SubmitStep.transcribing, SubmitStep.analyzing]);
    expect(i.aiDraft.isReady, isTrue);
    expect(i.aiDraft.title, 'Ouvrier sans casque');
    expect(i.aiDraft.suggestedSeverity, Severity.high);
    expect(i.aiDraft.questions, ['Y a-t-il un blessé ?']);
    expect(i.aiDraft.detectionSummary, ['Sans casque']);
  });

  test('a second analysis only sends new files and removes deleted ones, without recreating', () async {
    final api = FakeApi()..aiStatuses = ['done'];
    final repo = IncidentsRepository(api);
    final d = draft();
    await repo.analyze(d, pollEvery: fast);
    api.calls.clear();
    d.photoPaths
      ..remove('/tmp/a.jpg')
      ..add('/tmp/c.jpg');
    await repo.analyze(d, pollEvery: fast);
    expect(api.created, 1);
    expect(api.calls, contains('DELETE /incidents/i1/media/m1'));
    expect(api.calls.where((c) => c.startsWith('UPLOAD')).toList(), ['UPLOAD c.jpg image/jpeg']);
    expect(d.uploaded.keys, unorderedEquals(['/tmp/b.png', '/tmp/note.m4a#fr', '/tmp/c.jpg']));
  });

  test('changing the spoken language sends the note again for a new transcription', () async {
    final api = FakeApi()..aiStatuses = ['done'];
    final repo = IncidentsRepository(api);
    final d = draft();
    await repo.analyze(d, pollEvery: fast);
    api.calls.clear();
    d.voiceLanguage = VoiceLanguage.ar;
    await repo.analyze(d, pollEvery: fast);
    expect(api.calls, contains('DELETE /incidents/i1/media/m3'));
    expect(api.calls.where((c) => c.startsWith('UPLOAD')).toList(), ['UPLOAD note.m4a audio/mp4 {language: ar}']);
    expect(VoiceLanguageX.parse('ar'), VoiceLanguage.ar);
    expect(VoiceLanguageX.parse(null), VoiceLanguage.fr);
  });

  test('retry asks for a new transcription of a note that failed', () async {
    final api = FakeApi()
      ..aiStatuses = ['done']
      ..transcriptStatus = 'unavailable';
    final repo = IncidentsRepository(api);
    final d = draft();
    await repo.analyze(d, pollEvery: fast);
    expect(api.calls.where((c) => c.endsWith('/transcribe')), isNotEmpty);
  });

  test('a slow transcription is waited for instead of analysing the photos alone', () async {
    final api = FakeApi()
      ..aiStatuses = ['done']
      ..transcriptionBusy = 2;
    final i = await IncidentsRepository(api).analyze(draft(), pollEvery: fast);
    expect(api.calls.where((c) => c == 'POST /incidents/i1/ai-draft').length, 3);
    expect(i.aiDraft.isReady, isTrue);
  });

  test('when the AI is down, analyze returns and the form stays manual', () async {
    final api = FakeApi()..aiFails = true;
    final i = await IncidentsRepository(api).analyze(draft(), pollEvery: fast);
    expect(i.aiDraft.isReady, isFalse);
  });

  test('send writes the form values, records the AI fields kept, then submits', () async {
    final api = FakeApi()..aiStatuses = ['done'];
    final repo = IncidentsRepository(api);
    final d = draft(description: 'Écrit à la main');
    await repo.analyze(d, pollEvery: fast);
    final sent = await repo.send(d, aiFields: ['title', 'type'], onStep: (_) {}, pollEvery: fast);
    expect(api.patched, {'title': 'Fuite pompe', 'description': 'Écrit à la main', 'type': 'leak', 'severity': 'high'});
    expect(api.accepted, {'fields': ['title', 'type']});
    expect(api.calls.indexOf('PATCH /incidents/i1'), lessThan(api.calls.indexOf('POST /incidents/i1/transitions')));
    expect(sent.status, IncidentStatus.submitted);
    expect(api.calls.where((c) => c.startsWith('UPLOAD')), hasLength(3)); // rien de renvoyé
  });

  test('send without AI uses the transcript as description', () async {
    final api = FakeApi();
    final d = draft();
    final steps = <SubmitStep>[];
    final r = await IncidentsRepository(api).send(d, onStep: steps.add, pollEvery: fast);
    expect(r.status, IncidentStatus.submitted);
    expect(api.patched!['description'], 'fuite sur la vanne');
    expect(api.accepted, isNull);
    expect(steps.last, SubmitStep.done);
  });

  test('sends without text when transcription is unavailable', () async {
    final api = FakeApi()..transcriptStatus = 'unavailable';
    final r = await IncidentsRepository(api).send(draft(), onStep: (_) {}, pollEvery: fast);
    expect(r.status, IncidentStatus.submitted);
    expect(api.patched!['description'], '');
  });

  test('a retry after a failed upload does not resend files already sent', () async {
    final api = FakeApi()..failOnUploadOf = '/tmp/b.png';
    final repo = IncidentsRepository(api);
    final d = draft(description: 'x');
    await expectLater(repo.send(d, onStep: (_) {}, pollEvery: fast), throwsA(isA<ApiException>()));
    expect(d.uploaded.keys, ['/tmp/a.jpg']);

    api.failOnUploadOf = null;
    api.calls.clear();
    await repo.send(d, onStep: (_) {}, pollEvery: fast);
    expect(api.calls.where((c) => c.startsWith('UPLOAD')).toList(), ['UPLOAD b.png image/png', 'UPLOAD note.m4a audio/mp4 {language: fr}']);
    expect(api.created, 1);
  });
}
