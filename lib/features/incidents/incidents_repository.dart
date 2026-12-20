import '../../core/api_client.dart';
import 'incident.dart';

/// Brouillon saisi sur le téléphone avant envoi.
class IncidentDraft {
  IncidentDraft({required this.clientUuid});

  final String clientUuid;
  String title = '';
  String description = '';
  IncidentType type = IncidentType.other;
  Severity severity = Severity.medium;
  String place = '';
  double? lat;
  double? lng;
  final DateTime occurredAt = DateTime.now();
  final List<String> photoPaths = [];
  String? audioPath;

  Map<String, dynamic> toJson() => {
        'title': title.trim(),
        if (description.trim().isNotEmpty) 'description': description.trim(),
        'type': type.api,
        'severity': severity.api,
        if (place.trim().isNotEmpty) 'place': place.trim(),
        if (lat != null && lng != null) 'location': {'lat': lat, 'lng': lng},
        'occurredAt': occurredAt.toUtc().toIso8601String(),
        'clientUuid': clientUuid,
      };
}

enum SubmitStep { creating, uploadingPhotos, uploadingAudio, transcribing, analyzing, sending, done }

/// Champs retenus par l'inspecteur après relecture de la proposition de l'IA.
class AcceptedFields {
  const AcceptedFields({required this.title, required this.description, required this.type, required this.severity});

  final String title;
  final String description;
  final IncidentType type;
  final Severity severity;

  Map<String, dynamic> toJson() =>
      {'title': title.trim(), 'description': description.trim(), 'type': type.api, 'severity': severity.api};
}

class IncidentsRepository {
  IncidentsRepository(this.api);

  final ApiClient api;

  Future<List<Incident>> mine() async {
    final res = await api.get('/incidents?mine=true&limit=50');
    return ((res['items'] as List?) ?? const []).map((j) => Incident.fromJson(j as Map<String, dynamic>)).toList();
  }

  Future<Incident> get(String id) async => Incident.fromJson(await api.get('/incidents/$id'));

  Future<Incident> transition(String id, IncidentStatus to, {String? comment}) async =>
      Incident.fromJson(await api.post('/incidents/$id/transitions', {'to': to.api, 'comment': comment}));

  Future<Incident> update(String id, Map<String, dynamic> fields) async =>
      Incident.fromJson(await api.patch('/incidents/$id', fields));

  /// Étape 1 : brouillon → fichiers → transcription → proposition de l'IA.
  /// Peut être relancée après une erreur : le même clientUuid retrouve le brouillon,
  /// et les fichiers déjà envoyés (dans [uploaded]) ne sont pas renvoyés.
  /// L'incident renvoyé porte la proposition dans [Incident.aiDraft] (prête ou non).
  Future<Incident> prepare(
    IncidentDraft draft, {
    required void Function(SubmitStep step) onStep,
    Set<String>? uploaded,
    bool useAi = true,
    Duration transcriptWait = const Duration(seconds: 45),
    Duration aiWait = const Duration(seconds: 150),
    Duration pollEvery = const Duration(seconds: 2),
  }) async {
    final done = uploaded ?? <String>{};
    onStep(SubmitStep.creating);
    var incident = Incident.fromJson(await api.post('/incidents', draft.toJson()));
    if (!incident.canEdit) return incident; // déjà envoyé (renvoi hors ligne)

    onStep(SubmitStep.uploadingPhotos);
    for (final path in draft.photoPaths) {
      if (done.contains(path)) continue;
      await api.upload('/incidents/${incident.id}/media', path,
          filename: path.split(RegExp(r'[\\/]')).last, contentType: _imageType(path));
      done.add(path);
    }
    final audio = draft.audioPath;
    if (audio != null && !done.contains(audio)) {
      onStep(SubmitStep.uploadingAudio);
      await api.upload('/incidents/${incident.id}/media', audio, filename: 'note.m4a', contentType: 'audio/mp4');
      done.add(audio);
    }
    if (audio != null) {
      onStep(SubmitStep.transcribing);
      await _waitForTranscript(incident.id, transcriptWait, pollEvery);
    }

    if (useAi && (draft.photoPaths.isNotEmpty || audio != null)) {
      onStep(SubmitStep.analyzing);
      try {
        await api.post('/incidents/${incident.id}/ai-draft', null);
        incident = await _waitForAi(incident.id, aiWait, pollEvery);
      } on ApiException {
        incident = await get(incident.id); // IA indisponible : on continue sans
      }
    } else {
      incident = await get(incident.id);
    }
    return incident;
  }

  /// Étape 2 : applique les champs validés (ou, sans IA, la transcription) puis envoie.
  Future<Incident> finalize(
    Incident incident,
    IncidentDraft draft, {
    AcceptedFields? accepted,
    required void Function(SubmitStep step) onStep,
  }) async {
    if (incident.canEdit) {
      if (accepted != null) {
        await api.post('/incidents/${incident.id}/ai-draft/accept', accepted.toJson());
      } else if (draft.description.trim().isEmpty && incident.transcript.isNotEmpty) {
        await update(incident.id, {'description': incident.transcript});
        draft.description = incident.transcript;
      }
      onStep(SubmitStep.sending);
      incident = await transition(incident.id, IncidentStatus.submitted);
    }
    onStep(SubmitStep.done);
    return incident;
  }

  /// Envoi direct, sans relecture de l'IA.
  Future<Incident> submit(
    IncidentDraft draft, {
    required void Function(SubmitStep step) onStep,
    Set<String>? uploaded,
    Duration transcriptWait = const Duration(seconds: 45),
  }) async {
    final i = await prepare(draft, onStep: onStep, uploaded: uploaded, useAi: false, transcriptWait: transcriptWait);
    return finalize(i, draft, onStep: onStep);
  }

  Future<Incident> _waitForAi(String id, Duration max, Duration every) async {
    final end = DateTime.now().add(max);
    var incident = await get(id);
    while (incident.aiDraft.status == 'pending' && DateTime.now().isBefore(end)) {
      await Future<void>.delayed(every);
      incident = await get(id);
    }
    return incident;
  }

  Future<String?> _waitForTranscript(String id, Duration max, Duration every) async {
    final end = DateTime.now().add(max);
    while (DateTime.now().isBefore(end)) {
      final audio = (await get(id)).audios;
      if (audio.isEmpty) return null;
      final status = audio.first.transcriptStatus;
      if (status == 'done') return audio.first.transcriptText;
      if (status != 'pending') return null; // failed / unavailable : on envoie sans
      await Future<void>.delayed(every);
    }
    return null;
  }

  static String _imageType(String path) {
    final p = path.toLowerCase();
    if (p.endsWith('.png')) return 'image/png';
    if (p.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }
}
