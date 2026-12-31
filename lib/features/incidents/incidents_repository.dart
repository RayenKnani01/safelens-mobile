import 'dart:io';
import '../../core/i18n.dart';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/api_client.dart';
import '../../core/offline_cache.dart';
import '../auth/user.dart';
import 'incident.dart';

/// Langue parlée dans la note vocale : indiquée à Whisper pour une transcription fiable.
enum VoiceLanguage { ar, fr, en }

extension VoiceLanguageX on VoiceLanguage {
  String get api => name;

  String get label => switch (this) {
        VoiceLanguage.ar => 'العربية',
        VoiceLanguage.fr => tr('Français'),
        VoiceLanguage.en => tr('English'),
      };

  static VoiceLanguage parse(String? v) =>
      VoiceLanguage.values.firstWhere((l) => l.name == v, orElse: () => VoiceLanguage.fr);
}

/// Mémorise la dernière langue choisie par l'inspecteur.
class VoiceLanguagePrefs {
  VoiceLanguagePrefs([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'safelens.voiceLanguage';
  final FlutterSecureStorage _storage;

  Future<VoiceLanguage> read() async {
    try {
      return VoiceLanguageX.parse(await _storage.read(key: _key));
    } catch (_) {
      return VoiceLanguage.fr;
    }
  }

  Future<void> write(VoiceLanguage l) async {
    try {
      await _storage.write(key: _key, value: l.api);
    } catch (_) {}
  }
}

/// Brouillon saisi sur le téléphone avant envoi.
/// Titre, type et gravité peuvent rester vides : l'IA les propose, l'inspecteur décide.
class IncidentDraft {
  IncidentDraft({required this.clientUuid, DateTime? occurredAt}) : occurredAt = occurredAt ?? DateTime.now();

  final String clientUuid;
  String title = '';
  String description = '';
  IncidentType? type;
  Severity? severity;
  String place = '';
  /// Site pétrolier choisi (carte), facultatif.
  String? siteId;

  /// Zone du site, facultative. [_zoned] : elle a déjà été choisie, donc l'enlever doit aussi partir au serveur.
  String? get zoneId => _zoneId;
  String? _zoneId;
  bool _zoned = false;
  set zoneId(String? id) {
    _zoneId = id;
    if (id != null) _zoned = true;
  }

  double? lat;
  double? lng;
  final DateTime occurredAt;
  final List<String> photoPaths = [];
  String? audioPath;
  VoiceLanguage voiceLanguage = VoiceLanguage.fr;

  /// Clé d'envoi de la note : changer de langue renvoie la note pour une nouvelle transcription.
  String? get audioKey => audioPath == null ? null : '$audioPath#${voiceLanguage.api}';

  /// Rempli après la création côté serveur.
  String? incidentId;

  /// Fichiers déjà envoyés : chemin local → id du média sur le serveur.
  final Map<String, String> uploaded = {};

  /// Création du brouillon serveur : seulement ce qui est déjà connu.
  Map<String, dynamic> toCreateJson() => {
        if (title.trim().isNotEmpty) 'title': title.trim(),
        if (type != null) 'type': type!.api,
        if (severity != null) 'severity': severity!.api,
        if (place.trim().isNotEmpty) 'place': place.trim(),
        if (siteId != null) 'siteId': siteId,
        if (siteId != null && zoneId != null) 'zoneId': zoneId,
        if (lat != null && lng != null) 'location': {'lat': lat, 'lng': lng},
        'occurredAt': occurredAt.toUtc().toIso8601String(),
        'clientUuid': clientUuid,
      };

  /// Valeurs finales envoyées au moment de l'envoi.
  Map<String, dynamic> toFieldsJson() => {
        'title': title.trim(),
        'description': description.trim(),
        'type': (type ?? IncidentType.other).api,
        'severity': (severity ?? Severity.medium).api,
        if (place.trim().isNotEmpty) 'place': place.trim(),
        if (siteId != null) 'siteId': siteId,
        if (siteId != null && _zoned) 'zoneId': zoneId,
        // La position arrive parfois après la création du brouillon : on l'envoie aussi ici.
        if (lat != null && lng != null) 'location': {'lat': lat, 'lng': lng},
      };

  bool get hasMedia => photoPaths.isNotEmpty || audioPath != null;

  /// Sauvegarde locale (file d'attente hors ligne).
  Map<String, dynamic> toJson() => {
        'clientUuid': clientUuid,
        'title': title,
        'description': description,
        'type': type?.api,
        'severity': severity?.api,
        'place': place,
        'siteId': siteId,
        'zoneId': zoneId,
        'zoned': _zoned,
        'lat': lat,
        'lng': lng,
        'occurredAt': occurredAt.toUtc().toIso8601String(),
        'photoPaths': photoPaths,
        'audioPath': audioPath,
        'voiceLanguage': voiceLanguage.api,
        'incidentId': incidentId,
        'uploaded': uploaded,
      };

  factory IncidentDraft.fromJson(Map<String, dynamic> j) {
    final d = IncidentDraft(
      clientUuid: j['clientUuid'] as String,
      occurredAt: DateTime.tryParse(j['occurredAt'] as String? ?? '')?.toLocal(),
    )
      ..title = j['title'] as String? ?? ''
      ..description = j['description'] as String? ?? ''
      ..type = j['type'] == null ? null : IncidentTypeX.parse(j['type'] as String?)
      ..severity = j['severity'] == null ? null : SeverityX.parse(j['severity'] as String?)
      ..place = j['place'] as String? ?? ''
      ..siteId = j['siteId'] as String?
      ..zoneId = j['zoneId'] as String?
      ..lat = (j['lat'] as num?)?.toDouble()
      ..lng = (j['lng'] as num?)?.toDouble()
      ..audioPath = j['audioPath'] as String?
      ..voiceLanguage = VoiceLanguageX.parse(j['voiceLanguage'] as String?)
      ..incidentId = j['incidentId'] as String?;
    d._zoned = j['zoned'] == true;
    d.photoPaths.addAll(((j['photoPaths'] as List?) ?? const []).cast<String>());
    d.uploaded.addAll(((j['uploaded'] as Map?) ?? const {}).cast<String, String>());
    return d;
  }
}

enum SubmitStep { creating, uploadingPhotos, uploadingAudio, transcribing, analyzing, sending, done }

class IncidentsRepository {
  IncidentsRepository(this.api);

  final ApiClient api;

  /// Zone précisée après l'envoi, par un responsable du site.
  Future<Incident> setZone(String id, String? zoneId) async => Incident.fromJson(await api.patch('/incidents/$id/zone', {'zoneId': zoneId}));

  Future<List<Incident>> mine() async {
    final res = await OfflineCache.instance.through('incidents', () => api.get('/incidents?mine=true&limit=50'));
    return ((res['items'] as List?) ?? const []).map((j) => Incident.fromJson(j as Map<String, dynamic>)).toList();
  }

  Future<Incident> get(String id) async => Incident.fromJson(await api.get('/incidents/$id'));

  /// Rapports qui attendent une décision : ceux de ses sites pour un superviseur, tous pour le responsable HSE.
  Future<({List<Incident> items, int total})> toReview(User u, {int limit = 50}) async {
    final hse = u.role == Role.hseManager;
    final r = await api.get('/incidents?status=submitted,approved${hse ? ',verification' : ''}${!hse && u.siteIds.isNotEmpty ? '&mySites=true' : ''}&limit=$limit');
    final items = ((r['items'] as List?) ?? const []).map((j) => Incident.fromJson(j as Map<String, dynamic>)).toList();
    return (items: items, total: (r['total'] as num?)?.toInt() ?? items.length);
  }

  /// Mes rapports qui vont faire évacuer un site, ou qui attendent ma réponse.
  Future<List<Incident>> evacuations() async => [for (final j in await api.getList('/incidents/evacuation/mine')) Incident.fromJson(j as Map<String, dynamic>)];

  /// cancel : pas de danger ; now : tout de suite ; site : dire quel site évacuer.
  Future<Incident> decideEvacuation(String id, String action, {String? siteId}) async =>
      Incident.fromJson(await api.post('/incidents/$id/evacuation', {'action': action, if (siteId != null) 'siteId': siteId}));

  Future<Incident> transition(String id, IncidentStatus to, {String? comment}) async =>
      Incident.fromJson(await api.post('/incidents/$id/transitions', {'to': to.api, 'comment': comment}));

  Future<Incident> update(String id, Map<String, dynamic> fields) async =>
      Incident.fromJson(await api.patch('/incidents/$id', fields));

  /// Crée le brouillon côté serveur une seule fois (le clientUuid évite les doublons).
  Future<Incident> ensureCreated(IncidentDraft d) async {
    if (d.incidentId != null) return get(d.incidentId!);
    final i = Incident.fromJson(await api.post('/incidents', d.toCreateJson()));
    d.incidentId = i.id;
    return i;
  }

  /// Envoie les photos et la note qui ne le sont pas encore, retire celles supprimées sur le téléphone.
  Future<void> syncMedia(IncidentDraft d, {void Function(SubmitStep step)? onStep}) async {
    final id = d.incidentId!;
    final wanted = {...d.photoPaths, if (d.audioKey != null) d.audioKey!};
    for (final gone in d.uploaded.keys.where((p) => !wanted.contains(p)).toList()) {
      try {
        await api.delete('/incidents/$id/media/${d.uploaded[gone]}');
      } on ApiException catch (e) {
        if (e.statusCode != 404) rethrow;
      }
      d.uploaded.remove(gone);
    }
    for (final path in d.photoPaths) {
      if (d.uploaded.containsKey(path)) continue;
      onStep?.call(SubmitStep.uploadingPhotos);
      final m = await api.upload('/incidents/$id/media', path,
          filename: path.split(RegExp(r'[\\/]')).last, contentType: _imageType(path));
      d.uploaded[path] = '${m['id']}';
    }
    final audio = d.audioPath, key = d.audioKey;
    if (audio != null && key != null && !d.uploaded.containsKey(key)) {
      onStep?.call(SubmitStep.uploadingAudio);
      final m = await api.upload('/incidents/$id/media', audio,
          filename: isWav(audio) ? 'note.wav' : 'note.m4a', contentType: isWav(audio) ? 'audio/wav' : 'audio/mp4', fields: {'language': d.voiceLanguage.api});
      d.uploaded[key] = '${m['id']}';
    }
  }

  /// Analyse en arrière-plan pendant que l'inspecteur remplit le formulaire :
  /// brouillon → fichiers → transcription → proposition de l'IA.
  /// L'incident renvoyé porte la proposition dans [Incident.aiDraft] (prête, indisponible ou en échec).
  Future<Incident> analyze(
    IncidentDraft d, {
    void Function(SubmitStep step)? onStep,
    Duration transcriptWait = const Duration(seconds: 150),
    Duration aiWait = const Duration(seconds: 150),
    Duration pollEvery = const Duration(seconds: 2),
  }) async {
    onStep?.call(SubmitStep.creating);
    var incident = await ensureCreated(d);
    if (!incident.canEdit) return incident;
    await syncMedia(d, onStep: onStep);
    if (d.audioPath != null) {
      onStep?.call(SubmitStep.transcribing);
      await _retryFailedTranscripts(incident.id);
      // La première note après le démarrage du service IA peut prendre plus d'une minute (chargement de Whisper).
      await _waitForTranscript(incident.id, transcriptWait, pollEvery);
    }
    onStep?.call(SubmitStep.analyzing);
    final end = DateTime.now().add(transcriptWait);
    while (true) {
      try {
        await api.post('/incidents/${incident.id}/ai-draft', null);
        return await _waitForAi(incident.id, aiWait, pollEvery);
      } on ApiException catch (e) {
        // Transcription encore en cours côté serveur : on patiente au lieu d'analyser sans la note.
        if (e.statusCode == 400 && e.message.contains('transcription') && DateTime.now().isBefore(end)) {
          onStep?.call(SubmitStep.transcribing);
          await Future<void>.delayed(pollEvery * 2);
          continue;
        }
        return get(incident.id); // IA indisponible : le formulaire reste manuel
      }
    }
  }

  /// « Réessayer » après une panne du service IA : relance la transcription des notes en échec.
  Future<void> _retryFailedTranscripts(String id) async {
    final i = await get(id);
    for (final a in i.audios.where((a) => a.transcriptStatus == 'failed' || a.transcriptStatus == 'unavailable')) {
      try {
        await api.post('/incidents/$id/media/${a.id}/transcribe', null);
      } on ApiException {
        // toujours indisponible : l'analyse le dira
      }
    }
  }

  /// Envoi au superviseur avec les valeurs du formulaire.
  /// [aiFields] : champs gardés tels que l'IA les a proposés (traçabilité côté serveur).
  /// Sans description ni IA, la transcription de la note sert de description.
  Future<Incident> send(
    IncidentDraft d, {
    List<String> aiFields = const [],
    required void Function(SubmitStep step) onStep,
    Duration transcriptWait = const Duration(seconds: 45),
    Duration pollEvery = const Duration(seconds: 2),
  }) async {
    onStep(SubmitStep.creating);
    var incident = await ensureCreated(d);
    if (incident.canEdit) {
      await syncMedia(d, onStep: onStep);
      if (d.audioPath != null && d.description.trim().isEmpty) {
        onStep(SubmitStep.transcribing);
        final text = await _waitForTranscript(incident.id, transcriptWait, pollEvery);
        if (text != null && text.isNotEmpty) d.description = text;
      }
      onStep(SubmitStep.sending);
      await update(incident.id, d.toFieldsJson());
      if (aiFields.isNotEmpty) {
        try {
          await api.post('/incidents/${incident.id}/ai-draft/accept', {'fields': aiFields});
        } on ApiException {
          // traçabilité seulement : ne bloque pas l'envoi
        }
      }
      incident = await transition(incident.id, IncidentStatus.submitted);
    }
    onStep(SubmitStep.done);
    return incident;
  }

  Future<Incident> _waitForAi(String id, Duration max, Duration every) async {
    final end = DateTime.now().add(max);
    var incident = await get(id);
    while (incident.aiDraft.status == 'pending' && DateTime.now().isBefore(end)) {
      await _pause(every);
      incident = await get(id);
    }
    return incident;
  }

  /// Attend un peu, ou moins : la liaison en direct annonce que c'est prêt.
  Future<void> _pause(Duration every) => api.live.connected.value ? Future.any([Future<void>.delayed(every), api.live.next('incidents')]) : Future<void>.delayed(every);

  Future<String?> _waitForTranscript(String id, Duration max, Duration every) async {
    final end = DateTime.now().add(max);
    while (DateTime.now().isBefore(end)) {
      final audio = (await get(id)).audios;
      if (audio.isEmpty) return null;
      final status = audio.first.transcriptStatus;
      if (status == 'done') return audio.first.transcriptText;
      if (status != 'pending') return null; // failed / unavailable : on envoie sans
      await _pause(every);
    }
    return null;
  }

  /// Type d'après les premiers octets (le sélecteur d'images garde parfois une extension trompeuse).
  static String _imageType(String path) {
    try {
      final f = File(path).openSync();
      final b = f.readSync(12);
      f.closeSync();
      if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return 'image/jpeg';
      if (b.length >= 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return 'image/png';
      if (b.length >= 12 && String.fromCharCodes(b.sublist(8, 12)) == 'WEBP') return 'image/webp';
    } catch (_) {}
    final p = path.toLowerCase();
    if (p.endsWith('.png')) return 'image/png';
    if (p.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }
}
