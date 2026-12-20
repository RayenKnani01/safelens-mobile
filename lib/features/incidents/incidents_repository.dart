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

enum SubmitStep { creating, uploadingPhotos, uploadingAudio, transcribing, sending, done }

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

  /// Envoi complet : brouillon → fichiers → transcription → envoi.
  /// Peut être relancé après une erreur : le même clientUuid retrouve le brouillon,
  /// et les fichiers déjà envoyés (dans [uploaded]) ne sont pas renvoyés.
  Future<Incident> submit(
    IncidentDraft draft, {
    required void Function(SubmitStep step) onStep,
    Set<String>? uploaded,
    Duration transcriptWait = const Duration(seconds: 45),
  }) async {
    final done = uploaded ?? <String>{};
    onStep(SubmitStep.creating);
    var incident = Incident.fromJson(await api.post('/incidents', draft.toJson()));

    if (incident.status == IncidentStatus.draft || incident.status == IncidentStatus.returned) {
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

      // Attend la transcription pour remplir la description si l'inspecteur ne l'a pas écrite.
      if (audio != null && draft.description.trim().isEmpty) {
        onStep(SubmitStep.transcribing);
        final text = await _waitForTranscript(incident.id, transcriptWait);
        if (text != null && text.isNotEmpty) {
          await update(incident.id, {'description': text});
          draft.description = text;
        }
      }

      onStep(SubmitStep.sending);
      incident = await transition(incident.id, IncidentStatus.submitted);
    }
    onStep(SubmitStep.done);
    return incident;
  }

  Future<String?> _waitForTranscript(String id, Duration max) async {
    final end = DateTime.now().add(max);
    while (DateTime.now().isBefore(end)) {
      final audio = (await get(id)).audios;
      if (audio.isEmpty) return null;
      final status = audio.first.transcriptStatus;
      if (status == 'done') return audio.first.transcriptText;
      if (status != 'pending') return null; // failed / unavailable : on envoie sans
      await Future<void>.delayed(const Duration(seconds: 2));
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
