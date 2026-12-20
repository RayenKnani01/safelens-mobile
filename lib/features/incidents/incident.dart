import 'package:flutter/material.dart';

import '../../core/theme.dart';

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
        IncidentStatus.draft => 'Brouillon',
        IncidentStatus.submitted => 'Envoyé',
        IncidentStatus.returned => 'À corriger',
        IncidentStatus.approved => 'Validé',
        IncidentStatus.actionsInProgress => 'Actions en cours',
        IncidentStatus.verification => 'En vérification',
        IncidentStatus.closed => 'Clôturé',
      };

  Color get color => switch (this) {
        IncidentStatus.draft => SafeLensColors.muted,
        IncidentStatus.submitted => SafeLensColors.orange,
        IncidentStatus.returned => SafeLensColors.critical,
        IncidentStatus.approved => const Color(0xFF1D4ED8),
        IncidentStatus.actionsInProgress => const Color(0xFF4338CA),
        IncidentStatus.verification => const Color(0xFF7E22CE),
        IncidentStatus.closed => SafeLensColors.success,
      };
}

extension SeverityX on Severity {
  String get api => name;
  static Severity parse(String? v) => Severity.values.firstWhere((s) => s.name == v, orElse: () => Severity.medium);

  String get label => switch (this) {
        Severity.low => 'Faible',
        Severity.medium => 'Moyenne',
        Severity.high => 'Élevée',
        Severity.critical => 'Critique',
      };

  Color get color => switch (this) {
        Severity.low => const Color(0xFF64748B),
        Severity.medium => const Color(0xFFCA8A04),
        Severity.high => const Color(0xFFEA580C),
        Severity.critical => SafeLensColors.critical,
      };
}

extension IncidentTypeX on IncidentType {
  String get api => _typeApi[this]!;
  static IncidentType parse(String? v) => _fromApi(_typeApi, v, IncidentType.other);

  String get label => switch (this) {
        IncidentType.ppe => 'EPI manquant',
        IncidentType.fire => 'Feu',
        IncidentType.smoke => 'Fumée',
        IncidentType.leak => 'Fuite',
        IncidentType.spill => 'Déversement',
        IncidentType.fall => 'Chute / hauteur',
        IncidentType.electrical => 'Électrique',
        IncidentType.nearMiss => 'Presque-accident',
        IncidentType.other => 'Autre',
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
    this.lat,
    this.lng,
  });

  factory Incident.fromJson(Map<String, dynamic> j) {
    final loc = j['location'] as Map<String, dynamic>?;
    return Incident(
      id: j['id'] as String,
      reference: j['reference'] as String,
      title: j['title'] as String,
      description: (j['description'] as String?) ?? '',
      type: IncidentTypeX.parse(j['type'] as String?),
      severity: SeverityX.parse(j['severity'] as String?),
      status: IncidentStatusX.parse(j['status'] as String?),
      place: (j['place'] as String?) ?? '',
      occurredAt: DateTime.parse(j['occurredAt'] as String).toLocal(),
      lat: (loc?['lat'] as num?)?.toDouble(),
      lng: (loc?['lng'] as num?)?.toDouble(),
      media: ((j['media'] as List?) ?? const []).map((m) => MediaItem.fromJson(m as Map<String, dynamic>)).toList(),
      history: ((j['history'] as List?) ?? const []).map((h) => HistoryEntry.fromJson(h as Map<String, dynamic>)).toList(),
      allowedTransitions: ((j['allowedTransitions'] as List?) ?? const [])
          .map((t) => IncidentStatusX.parse((t as Map<String, dynamic>)['to'] as String?))
          .toList(),
      canEdit: (j['canEdit'] as bool?) ?? false,
    );
  }

  final String id;
  final String reference;
  final String title;
  final String description;
  final IncidentType type;
  final Severity severity;
  final IncidentStatus status;
  final String place;
  final DateTime occurredAt;
  final double? lat;
  final double? lng;
  final List<MediaItem> media;
  final List<HistoryEntry> history;
  final List<IncidentStatus> allowedTransitions;
  final bool canEdit;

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
