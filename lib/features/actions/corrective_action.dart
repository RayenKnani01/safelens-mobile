import 'dart:io';
import '../../core/i18n.dart';

import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/offline_cache.dart';
import '../../core/theme.dart';
import '../incidents/incident.dart';

enum ActionStatus { open, done, verified }

extension ActionStatusX on ActionStatus {
  static ActionStatus parse(String? v) => ActionStatus.values.firstWhere((s) => s.name == v, orElse: () => ActionStatus.open);

  String get label => switch (this) {
        ActionStatus.open => tr('À faire'),
        ActionStatus.done => tr('En vérification'),
        ActionStatus.verified => tr('Validée'),
      };
}

/// Action corrective confiée à l'utilisateur.
class CorrectiveAction {
  CorrectiveAction({
    required this.id,
    required this.title,
    required this.description,
    required this.dueDate,
    required this.status,
    required this.overdue,
    required this.fromAi,
    required this.incidentId,
    required this.incidentReference,
    required this.incidentTitle,
    required this.place,
    required this.siteName,
    required this.severity,
    required this.createdBy,
    required this.completionNote,
    required this.proofUrl,
    required this.rejectedComment,
    required this.canComplete,
  });

  final String id;
  final String title;
  final String description;
  final DateTime dueDate;
  final ActionStatus status;
  final bool overdue;
  final bool fromAi;
  final String incidentId;
  final String incidentReference;
  final String incidentTitle;
  final String place;
  final String? siteName;
  final Severity severity;
  final String? createdBy;
  final String completionNote;
  final String? proofUrl;
  /// Commentaire du superviseur quand l'action est à reprendre.
  final String? rejectedComment;
  final bool canComplete;

  factory CorrectiveAction.fromJson(Map<String, dynamic> j) {
    final i = (j['incident'] as Map<String, dynamic>?) ?? const {};
    final history = ((j['history'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final last = history.isEmpty ? null : history.last;
    return CorrectiveAction(
      id: j['id'] as String,
      title: j['title'] as String? ?? '',
      description: j['description'] as String? ?? '',
      dueDate: DateTime.parse(j['dueDate'] as String).toLocal(),
      status: ActionStatusX.parse(j['status'] as String?),
      overdue: j['overdue'] as bool? ?? false,
      fromAi: j['fromAi'] as bool? ?? false,
      incidentId: i['id'] as String? ?? '',
      incidentReference: i['reference'] as String? ?? '',
      incidentTitle: i['title'] as String? ?? '',
      place: i['place'] as String? ?? '',
      siteName: i['siteName'] as String?,
      severity: SeverityX.parse(i['severity'] as String?),
      createdBy: (j['createdBy'] as Map<String, dynamic>?)?['fullName'] as String?,
      completionNote: j['completionNote'] as String? ?? '',
      proofUrl: j['proofUrl'] as String?,
      rejectedComment: last?['event'] == 'rejected' ? last!['comment'] as String? : null,
      canComplete: j['canComplete'] as bool? ?? false,
    );
  }

  /// Couleur de l'état (retard en rouge).
  Color get color => overdue
      ? SafeLensColors.red
      : switch (status) {
          ActionStatus.open => SafeLensColors.amber,
          ActionStatus.done => SafeLensColors.violet,
          ActionStatus.verified => SafeLensColors.teal,
        };

  String get statusLabel => overdue ? tr('En retard') : status.label;
}

class ActionsRepository {
  ActionsRepository(this.api);

  final ApiClient api;

  Future<List<CorrectiveAction>> mine() async =>
      (await OfflineCache.instance.through('actions', () => api.getList('/actions?scope=mine'))).map((j) => CorrectiveAction.fromJson(j as Map<String, dynamic>)).toList();

  Future<CorrectiveAction> get(String id) async => CorrectiveAction.fromJson(await api.get('/actions/$id'));

  /// Déclare l'action réalisée avec une photo preuve.
  Future<CorrectiveAction> complete(String id, String photoPath, String note) async {
    final name = photoPath.split(RegExp(r'[\\/]')).last;
    return CorrectiveAction.fromJson(await api.upload('/actions/$id/complete', photoPath,
        filename: name, contentType: imageType(photoPath), fields: {'note': note}));
  }
}

/// Type d'une image d'après ses premiers octets.
String imageType(String path) {
  try {
    final f = File(path).openSync();
    final b = f.readSync(12);
    f.closeSync();
    if (b.length >= 8 && b[0] == 0x89 && b[1] == 0x50) return 'image/png';
    if (b.length >= 12 && String.fromCharCodes(b.sublist(8, 12)) == 'WEBP') return 'image/webp';
  } catch (_) {}
  return 'image/jpeg';
}
