import 'package:flutter/material.dart';
import '../../core/i18n.dart';

import '../../core/api_client.dart';
import '../../core/theme.dart';

class AppNotification {
  AppNotification({
    required this.id,
    required this.kind,
    this.targetId,
    required this.title,
    required this.body,
    required this.incidentId,
    required this.actionId,
    required this.read,
    required this.createdAt,
  });

  final String id;
  final String kind;
  final String? targetId;
  final String title;
  final String body;
  final String? incidentId;
  final String? actionId;
  bool read;
  final DateTime createdAt;

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
        id: j['id'] as String,
        kind: j['kind'] as String? ?? '',
        targetId: j['targetId'] as String?,
        title: j['title'] as String? ?? '',
        body: j['body'] as String? ?? '',
        incidentId: j['incidentId'] as String?,
        actionId: j['actionId'] as String?,
        read: j['read'] as bool? ?? false,
        createdAt: DateTime.parse(j['createdAt'] as String).toLocal(),
      );

  IconData get icon => switch (kind) {
        'incident_submitted' => Icons.assignment_outlined,
        'incident_to_verify' || 'action_done' => Icons.fact_check_rounded,
        'incident_returned' => Icons.assignment_return_outlined,
        'incident_approved' => Icons.verified_outlined,
        'incident_closed' => Icons.task_alt_rounded,
        'incident_critical' => Icons.warning_amber_rounded,
        'action_assigned' => Icons.assignment_ind_outlined,
        'action_rejected' => Icons.replay_rounded,
        'action_verified' => Icons.check_circle_outline_rounded,
        'action_overdue' => Icons.alarm_rounded,
        'action_escalated' => Icons.priority_high_rounded,
        'inspection_assigned' => Icons.checklist_rounded,
        'inspection_done' => Icons.fact_check_rounded,
        'inspection_reminder' => Icons.alarm_rounded,
        'inspection_overdue' => Icons.running_with_errors_rounded,
        'handover_posted' => Icons.record_voice_over_rounded,
        'monthly_report' => Icons.insights_rounded,
        'permit_to_approve' => Icons.draw_rounded,
        'ppe_unsafe' => Icons.back_hand_rounded,
        'ppe_low_stock' => Icons.inventory_2_rounded,
        'ppe_check_due' => Icons.fact_check_rounded,
        'ppe_requested' || 'ppe_given' || 'ppe_refused' || 'ppe_renewal' => Icons.health_and_safety_rounded,
        'permit_suspended' || 'permit_expired' => Icons.back_hand_rounded,
        'permit_expiring' => Icons.alarm_rounded,
        'permit_to_close' => Icons.fact_check_rounded,
        'permit_rejected' => Icons.block_rounded,
        'permit_approved' || 'permit_closed' => Icons.assignment_turned_in_rounded,
        'weather_alert' || 'weather_permit' || 'weather_test' => Icons.wb_sunny_rounded,
        'emergency_ended' => Icons.task_alt_rounded,
        'emergency_help' => Icons.priority_high_rounded,
        'emergency_started' || 'emergency_reminder' || 'emergency_drill' => Icons.campaign_rounded,
        _ => Icons.notifications_none_rounded,
      };

  Color get color => switch (kind) {
        'incident_critical' || 'action_overdue' || 'action_escalated' => SafeLensColors.red,
        'incident_returned' || 'action_rejected' => SafeLensColors.amber,
        'incident_approved' || 'incident_closed' || 'action_verified' => SafeLensColors.teal,
        'action_assigned' || 'inspection_assigned' || 'handover_posted' => SafeLensColors.petrol,
        'inspection_done' => SafeLensColors.teal,
        'inspection_overdue' => SafeLensColors.red,
        'inspection_reminder' => SafeLensColors.amber,
        'permit_suspended' || 'permit_expired' || 'permit_rejected' => SafeLensColors.red,
        'permit_expiring' || 'permit_to_close' || 'ppe_low_stock' || 'ppe_check_due' || 'ppe_renewal' => SafeLensColors.amber,
        'ppe_unsafe' || 'ppe_refused' => SafeLensColors.red,
        'ppe_given' => SafeLensColors.teal,
        'ppe_requested' => SafeLensColors.petrol,
        'permit_approved' || 'permit_closed' => SafeLensColors.teal,
        'permit_to_approve' => SafeLensColors.petrol,
        'emergency_started' || 'emergency_help' || 'emergency_reminder' => SafeLensColors.red,
        'emergency_drill' || 'weather_test' => SafeLensColors.petrol,
        'weather_permit' => SafeLensColors.red,
        'emergency_ended' => SafeLensColors.teal,
        _ => SafeLensColors.orange,
      };
}

class NotificationsRepository {
  NotificationsRepository(this.api);

  final ApiClient api;

  Future<({List<AppNotification> items, int unread})> list() async {
    final r = await api.get('/notifications?app=1'); // l'application est ouverte : le serveur ne fait pas sonner le téléphone
    final items = ((r['items'] as List?) ?? const []).map((j) => AppNotification.fromJson(j as Map<String, dynamic>)).toList();
    return (items: items, unread: (r['unread'] as num?)?.toInt() ?? 0);
  }

  Future<void> read(String id) => api.post('/notifications/$id/read', null);

  Future<void> readAll() => api.post('/notifications/read-all', null);

  /// L'application passe en arrière-plan : les alertes suivantes font sonner le téléphone.
  Future<void> away() => api.post('/notifications/away', null);
}

/// « il y a 5 min », « hier »…
String timeAgo(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return tr('à l’instant');
  if (d.inMinutes < 60) return tr('il y a {0} min', [d.inMinutes]);
  if (d.inHours < 24) return tr('il y a {0} h', [d.inHours]);
  if (d.inDays == 1) return tr('hier');
  return tr('il y a {0} j', [d.inDays]);
}
