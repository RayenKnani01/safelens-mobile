import 'package:flutter/material.dart';
import '../../core/i18n.dart';

import '../../core/theme.dart';
import '../emergency/emergency.dart' show EmergencyKind, EmergencyKindX;
import '../weather/weather.dart';

enum IncidentStatus { draft, submitted, returned, approved, actionsInProgress, verification, closed }

enum Severity { low, medium, high, critical }

enum IncidentType { ppe, fire, smoke, leak, spill, fall, electrical, nearMiss, other }

const _statusApi = {
  IncidentStatus.draft: 'draft',
  IncidentStatus.submitted: 'submitted',
  IncidentStatus.returned: 'returned',
  IncidentStatus.approved: 'approved',
  IncidentStatus.actionsInProgress: 'actions_in_progress',
  IncidentStatus.verification: 'verification',
  IncidentStatus.closed: 'closed',
};

const _typeApi = {
  IncidentType.ppe: 'ppe',
  IncidentType.fire: 'fire',
  IncidentType.smoke: 'smoke',
  IncidentType.leak: 'leak',
  IncidentType.spill: 'spill',
  IncidentType.fall: 'fall',
  IncidentType.electrical: 'electrical',
  IncidentType.nearMiss: 'near_miss',
  IncidentType.other: 'other',
};

T _fromApi<T>(Map<T, String> map, String? value, T fallback) =>
    map.entries.firstWhere((e) => e.value == value, orElse: () => MapEntry(fallback, '')).key;

extension IncidentStatusX on IncidentStatus {
  String get api => _statusApi[this]!;
  static IncidentStatus parse(String? v) => _fromApi(_statusApi, v, IncidentStatus.draft);

  String get label => switch (this) {
        IncidentStatus.draft => tr('Brouillon'),
        IncidentStatus.submitted => tr('Envoyé'),
        IncidentStatus.returned => tr('À corriger'),
        IncidentStatus.approved => tr('Validé'),
        IncidentStatus.actionsInProgress => tr('Actions en cours'),
        IncidentStatus.verification => tr('En vérification'),
        IncidentStatus.closed => tr('Clôturé'),
      };

  Color get color => switch (this) {
        IncidentStatus.draft => SafeLensColors.muted,
        IncidentStatus.submitted => SafeLensColors.petrol,
        IncidentStatus.returned => SafeLensColors.amber,
        IncidentStatus.approved => SafeLensColors.teal,
        IncidentStatus.actionsInProgress => SafeLensColors.orange,
        IncidentStatus.verification => SafeLensColors.sky,
        IncidentStatus.closed => SafeLensColors.muted,
      };

  Color get softColor => switch (this) {
        IncidentStatus.draft => SafeLensColors.line,
        IncidentStatus.submitted => SafeLensColors.softPetrol,
        IncidentStatus.returned => SafeLensColors.softAmber,
        IncidentStatus.approved => SafeLensColors.softTeal,
        IncidentStatus.actionsInProgress => SafeLensColors.softOrange,
        IncidentStatus.verification => SafeLensColors.softSky,
        IncidentStatus.closed => SafeLensColors.line,
      };
}

extension SeverityX on Severity {
  String get api => name;
  static Severity parse(String? v) => Severity.values.firstWhere((s) => s.name == v, orElse: () => Severity.medium);

  String get label => switch (this) {
        Severity.low => tr('Faible'),
        Severity.medium => tr('Moyenne'),
        Severity.high => tr('Élevée'),
        Severity.critical => tr('Critique'),
      };

  Color get color => switch (this) {
        Severity.low => SafeLensColors.teal,
        Severity.medium => SafeLensColors.amber,
        Severity.high => SafeLensColors.orange,
        Severity.critical => SafeLensColors.red,
      };

  Color get softColor => switch (this) {
        Severity.low => SafeLensColors.softTeal,
        Severity.medium => SafeLensColors.softAmber,
        Severity.high => SafeLensColors.softOrange,
        Severity.critical => SafeLensColors.softRed,
      };
}

extension IncidentTypeX on IncidentType {
  String get api => _typeApi[this]!;
  static IncidentType parse(String? v) => _fromApi(_typeApi, v, IncidentType.other);

  String get label => switch (this) {
        IncidentType.ppe => tr('EPI manquant'),
        IncidentType.fire => tr('Feu'),
        IncidentType.smoke => tr('Fumée'),
        IncidentType.leak => tr('Fuite'),
        IncidentType.spill => tr('Déversement'),
        IncidentType.fall => tr('Chute / hauteur'),
        IncidentType.electrical => tr('Électrique'),
        IncidentType.nearMiss => tr('Presque-accident'),
        IncidentType.other => tr('Autre'),
      };

  IconData get icon => switch (this) {
        IncidentType.ppe => Icons.engineering_outlined,
        IncidentType.fire => Icons.local_fire_department_outlined,
        IncidentType.smoke => Icons.cloud_outlined,
        IncidentType.leak => Icons.water_drop_outlined,
        IncidentType.spill => Icons.opacity,
        IncidentType.fall => Icons.height,
        IncidentType.electrical => Icons.bolt_outlined,
        IncidentType.nearMiss => Icons.warning_amber_outlined,
        IncidentType.other => Icons.report_outlined,
      };
}

class MediaItem {
  const MediaItem({
    required this.id,
    required this.kind,
    required this.url,
    required this.transcriptStatus,
    required this.transcriptText,
  });

  factory MediaItem.fromJson(Map<String, dynamic> j) {
    final t = (j['transcript'] as Map<String, dynamic>?) ?? const {};
    return MediaItem(
      id: j['id'] as String,
      kind: j['kind'] as String,
      url: j['url'] as String,
      transcriptStatus: (t['status'] as String?) ?? 'none',
      transcriptText: (t['text'] as String?) ?? '',
    );
  }

  final String id;
  final String kind; // photo | audio
  final String url;
  final String transcriptStatus; // none | pending | done | failed | unavailable
  final String transcriptText;

  bool get isPhoto => kind == 'photo';
}

/// Proposition de l'IA (détection + rapport LLM), à valider par l'inspecteur.
class AiDraft {
  const AiDraft({
    required this.status,
    this.error,
    this.detectionRan = false,
    this.detectedLabels = const [],
    this.title,
    this.description,
    this.type,
    this.hazards = const [],
    this.actions = const [],
    this.questions = const [],
    this.suggestedSeverity,
    this.riskScore,
    this.riskReason,
    this.riskJustification,
    this.analyzedMedia = const [],
    this.place,
    this.missingFields = const [],
    this.suggestedSiteId,
    this.suggestedSiteName,
    this.suggestedZoneId,
    this.accepted = false,
  });

  factory AiDraft.fromJson(Map<String, dynamic>? j) {
    if (j == null) return const AiDraft(status: 'none');
    final p = j['proposal'] as Map<String, dynamic>?;
    List<String> strings(Object? v) => ((v as List?) ?? const []).map((e) => '$e').toList();
    final labels = ((j['detections'] as List?) ?? const []).map((d) => (d as Map)['label'] as String).toList();
    return AiDraft(
      status: (j['status'] as String?) ?? 'none',
      error: j['error'] as String?,
      detectionRan: (j['detectionRan'] as bool?) ?? false,
      detectedLabels: labels,
      title: p?['title'] as String?,
      description: p?['description'] as String?,
      type: p == null ? null : IncidentTypeX.parse(p['type'] as String?),
      hazards: strings(p?['hazards']),
      actions: strings(p?['actions']),
      questions: strings(p?['questions']),
      suggestedSeverity: j['suggestedSeverity'] == null ? null : SeverityX.parse(j['suggestedSeverity'] as String?),
      riskScore: (j['riskScore'] as num?)?.toInt(),
      riskReason: j['riskReason'] as String?,
      riskJustification: (p?['risk_justification'] as String?)?.trim().isEmpty ?? true ? null : (p!['risk_justification'] as String).trim(),
      analyzedMedia: strings(j['analyzedMedia']),
      place: (p?['place'] as String?)?.trim().isEmpty ?? true ? null : (p!['place'] as String).trim(),
      missingFields: strings(j['missingFields']),
      suggestedSiteId: j['suggestedSiteId'] as String?,
      suggestedSiteName: j['suggestedSiteName'] as String?,
      suggestedZoneId: j['suggestedZoneId'] as String?,
      accepted: (j['accepted'] as bool?) ?? false,
    );
  }

  final String status; // none | pending | done | failed | unavailable
  final String? error;
  final bool detectionRan;
  final List<String> detectedLabels;
  final String? title;
  final String? description;
  final IncidentType? type;
  final List<String> hazards;
  final List<String> actions;
  final List<String> questions;
  final Severity? suggestedSeverity;
  final int? riskScore;
  final String? riskReason;
  /// Pourquoi l'IA a donné ces notes de probabilité et de conséquence.
  final String? riskJustification;
  final List<String> analyzedMedia;

  /// Lieu cité dans la note.
  final String? place;

  /// Champs que la note ne permet pas de remplir : type, place, severity, description, site.
  final List<String> missingFields;

  /// Site reconnu dans la note (« El Borma »…).
  final String? suggestedSiteId;
  final String? suggestedSiteName;

  /// Zone du site nommée dans la note.
  final String? suggestedZoneId;
  final bool accepted;

  bool get isReady => status == 'done' && title != null;

  /// Libellés lisibles des objets détectés, avec leur nombre.
  List<String> get detectionSummary {
    final names = {
      'person': tr('Personne'), 'helmet': tr('Casque'), 'no_helmet': tr('Sans casque'), 'vest': tr('Gilet'),
      'no_vest': tr('Sans gilet'), 'fire': tr('Flammes'), 'smoke': tr('Fumée'), 'spill': tr('Déversement'),
    };
    final counts = <String, int>{};
    for (final l in detectedLabels) {
      counts[l] = (counts[l] ?? 0) + 1;
    }
    return [for (final e in counts.entries) '${names[e.key] ?? e.key}${e.value > 1 ? ' ×${e.value}' : ''}'];
  }
}

/// Où en est l'évacuation décidée par le rapport. asking : à la personne de répondre (site inconnu, rapport ancien).
enum EvacuationStep { asking, counting, started, cancelled, skipped }

class AutoEvacuation {
  const AutoEvacuation({required this.status, required this.kind, this.siteId, this.siteName, this.left = Duration.zero});

  static AutoEvacuation? parse(Object? j) {
    if (j is! Map) return null;
    final status = EvacuationStep.values.where((s) => s.name == j['status']).firstOrNull;
    if (status == null) return null;
    return AutoEvacuation(
      status: status,
      kind: EmergencyKindX.parse(j['kind'] as String?),
      siteId: j['siteId'] as String?,
      siteName: j['siteName'] as String?,
      left: Duration(milliseconds: (((j['secondsLeft'] as num?) ?? 0) * 1000).round()),
    );
  }

  final EvacuationStep status;
  final EmergencyKind kind;
  final String? siteId, siteName;

  /// Temps qui reste, compté par le serveur : l'heure du téléphone peut être fausse.
  final Duration left;

  /// La personne peut encore répondre.
  bool get waits => status == EvacuationStep.asking || status == EvacuationStep.counting;
}

class HistoryEntry {
  const HistoryEntry({required this.at, required this.by, required this.to, this.comment});

  factory HistoryEntry.fromJson(Map<String, dynamic> j) => HistoryEntry(
        at: DateTime.parse(j['at'] as String).toLocal(),
        by: ((j['by'] as Map<String, dynamic>?)?['fullName'] as String?) ?? '—',
        to: IncidentStatusX.parse(j['to'] as String?),
        comment: j['comment'] as String?,
      );

  final DateTime at;
  final String by;
  final IncidentStatus to;
  final String? comment;
}

class Incident {
  const Incident({
    required this.id,
    required this.reference,
    required this.title,
    required this.description,
    required this.type,
    required this.severity,
    required this.status,
    required this.place,
    required this.occurredAt,
    required this.media,
    required this.history,
    required this.allowedTransitions,
    required this.canEdit,
    this.aiDraft = const AiDraft(status: 'none'),
    this.lat,
    this.lng,
    this.siteId,
    this.siteName,
    this.zoneId,
    this.zoneName,
    this.canSetZone = false,
    this.weather,
    this.evacuation,
    this.reporterId,
    this.reporterName,
    this.commentFor = const {},
  });

  /// Une information en plus : illisible, elle ne doit pas empêcher d'ouvrir ou d'envoyer un rapport.
  static HourWeather? _weather(Object? j) {
    if (j is! Map<String, dynamic>) return null;
    try {
      return HourWeather.fromJson(j);
    } catch (_) {
      return null;
    }
  }

  factory Incident.fromJson(Map<String, dynamic> j) {
    final loc = j['location'] as Map<String, dynamic>?;
    return Incident(
      id: j['id'] as String,
      reference: j['reference'] as String,
      title: (j['title'] as String?)?.trim().isNotEmpty ?? false ? (j['title'] as String).trim() : tr('Brouillon sans titre'),
      description: (j['description'] as String?) ?? '',
      type: IncidentTypeX.parse(j['type'] as String?),
      severity: SeverityX.parse(j['severity'] as String?),
      status: IncidentStatusX.parse(j['status'] as String?),
      place: (j['place'] as String?) ?? '',
      siteId: j['siteId'] as String?,
      siteName: j['siteName'] as String?,
      zoneId: j['zoneId'] as String?,
      zoneName: j['zoneName'] as String?,
      canSetZone: j['canSetZone'] == true,
      occurredAt: DateTime.parse(j['occurredAt'] as String).toLocal(),
      lat: (loc?['lat'] as num?)?.toDouble(),
      lng: (loc?['lng'] as num?)?.toDouble(),
      media: ((j['media'] as List?) ?? const []).map((m) => MediaItem.fromJson(m as Map<String, dynamic>)).toList(),
      history: ((j['history'] as List?) ?? const []).map((h) => HistoryEntry.fromJson(h as Map<String, dynamic>)).toList(),
      allowedTransitions: ((j['allowedTransitions'] as List?) ?? const [])
          .map((t) => IncidentStatusX.parse((t as Map<String, dynamic>)['to'] as String?))
          .toList(),
      commentFor: {
        for (final t in ((j['allowedTransitions'] as List?) ?? const []).cast<Map<String, dynamic>>())
          if (t['commentRequired'] == true) IncidentStatusX.parse(t['to'] as String?),
      },
      reporterId: (j['reporter'] as Map<String, dynamic>?)?['id'] as String?,
      reporterName: (j['reporter'] as Map<String, dynamic>?)?['fullName'] as String?,
      canEdit: (j['canEdit'] as bool?) ?? false,
      weather: _weather(j['weather']),
      evacuation: AutoEvacuation.parse(j['evacuation']),
      aiDraft: AiDraft.fromJson(j['aiDraft'] as Map<String, dynamic>?),
    );
  }

  final String id;
  final String reference;
  final String title;
  final String description;
  final IncidentType type;
  final Severity severity;
  final IncidentStatus status;
  final String? siteId;
  final String? siteName;
  final String? zoneId, zoneName;

  /// Un responsable du site peut préciser la zone d'un rapport envoyé.
  final bool canSetZone;
  final String place;
  final DateTime occurredAt;

  /// Évacuation décidée par l'analyse du rapport.
  final AutoEvacuation? evacuation;
  final double? lat;
  final double? lng;
  final List<MediaItem> media;
  final List<HistoryEntry> history;
  final List<IncidentStatus> allowedTransitions;

  /// Décisions à expliquer (renvoyer, rouvrir).
  final Set<IncidentStatus> commentFor;
  final String? reporterId, reporterName;
  final bool canEdit;

  /// Météo à cet endroit, à l'heure de l'incident ; null si elle n'est pas connue.
  final HourWeather? weather;
  final AiDraft aiDraft;

  /// Texte de la note vocale, s'il est disponible.
  String get transcript => audios.where((a) => a.transcriptStatus == 'done').map((a) => a.transcriptText).join(' ').trim();

  List<MediaItem> get photos => media.where((m) => m.isPhoto).toList();
  List<MediaItem> get audios => media.where((m) => !m.isPhoto).toList();

  /// Dernier commentaire de renvoi (ce que le superviseur demande de corriger).
  String? get returnComment {
    for (final h in history.reversed) {
      if (h.to == IncidentStatus.returned) return h.comment;
    }
    return null;
  }
}

String formatDateTime(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}
