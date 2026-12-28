import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/offline_cache.dart';
import '../../core/i18n.dart';
import '../auth/user.dart';

/// Un EPI du catalogue, écrit côté serveur.
class PpeItem {
  PpeItem.fromJson(Map<String, dynamic> j)
      : key = j['key'] as String,
        sizes = ((j['sizes'] as List?) ?? const []).cast<String>(),
        tracked = j['tracked'] == true;

  final String key;
  final List<String> sizes;

  /// Suivi pièce par pièce, avec un numéro de série.
  final bool tracked;
}

String ppeLabel(String key) => tr(switch (key) {
      'helmet' => 'Casque',
      'glasses' => 'Lunettes de protection',
      'ear' => 'Protection auditive',
      'gloves' => 'Gants',
      'boots' => 'Chaussures de sécurité',
      'vest' => 'Gilet haute visibilité',
      'coverall' => 'Combinaison ignifugée',
      'dust_mask' => 'Masque anti-poussière',
      'respirator' => 'Masque à cartouche',
      'harness' => 'Harnais',
      'gas_detector' => 'Détecteur de gaz portable',
      'scba' => 'Appareil respiratoire isolant',
      _ => key,
    });

IconData ppeIcon(String key) => switch (key) {
      'helmet' => Icons.sports_motorsports_rounded,
      'glasses' => Icons.remove_red_eye_rounded,
      'ear' => Icons.hearing_rounded,
      'gloves' => Icons.back_hand_rounded,
      'boots' => Icons.hiking_rounded,
      'vest' => Icons.checkroom_rounded,
      'coverall' => Icons.accessibility_new_rounded,
      'dust_mask' => Icons.masks_rounded,
      'respirator' => Icons.air_rounded,
      'harness' => Icons.link_rounded,
      'gas_detector' => Icons.sensors_rounded,
      'scba' => Icons.propane_tank_rounded,
      _ => Icons.shield_rounded,
    };

String ppeName(String item, {String size = '', String serial = '', int quantity = 1}) => [
      ppeLabel(item),
      if (size.isNotEmpty) tr('taille {0}', [size]),
      if (serial.isNotEmpty) tr('n° {0}', [serial]),
      if (quantity > 1) '× $quantity',
    ].join(' ');

DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String).toLocal();

/// Un EPI et une personne : demandé, remis, confirmé, puis rendu, usé ou perdu.
class PpeIssue {
  PpeIssue.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        siteId = j['siteId'] as String? ?? '',
        siteName = j['siteName'] as String?,
        item = j['item'] as String,
        size = j['size'] as String? ?? '',
        serial = j['serial'] as String? ?? '',
        quantity = (j['quantity'] as num?)?.toInt() ?? 1,
        status = j['status'] as String,
        reason = j['reason'] as String? ?? 'new',
        note = j['note'] as String? ?? '',
        holderName = j['holderName'] as String? ?? '',
        givenBy = (j['givenBy'] as Map?)?['fullName'] as String?,
        givenAt = _date(j['givenAt']),
        replaceAt = _date(j['replaceAt']),
        endedAt = _date(j['endedAt']),
        endComment = j['endComment'] as String? ?? '',
        due = j['due'] == true;

  final String id, siteId, item, size, serial, status, reason, note, holderName, endComment;
  final String? siteName, givenBy;
  final int quantity;
  final DateTime? givenAt, replaceAt, endedAt;

  /// À remplacer dans le mois, ou déjà dépassé.
  final bool due;

  String get name => ppeName(item, size: size, serial: serial, quantity: quantity);
  bool get requested => status == 'requested';

  /// Remis, mais la personne n'a pas encore confirmé.
  bool get toConfirm => status == 'given';
  bool get withMe => status == 'given' || status == 'held';
}

String reasonLabel(String r) => tr(switch (r) { 'worn' => 'Usé ou abîmé', 'lost' => 'Perdu', 'size' => 'Mauvaise taille', _ => 'Premier équipement' });

/// Harnais, détecteur ou appareil respiratoire, avec son prochain contrôle.
class PpeUnit {
  PpeUnit.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        siteId = j['siteId'] as String? ?? '',
        siteName = j['siteName'] as String?,
        item = j['item'] as String,
        serial = j['serial'] as String,
        state = j['state'] as String,
        nextCheckAt = _date(j['nextCheckAt']),
        holderName = j['holderName'] as String?;

  final String id, siteId, item, serial, state;
  final String? siteName, holderName;
  final DateTime? nextCheckAt;

  bool get overdue => state == 'overdue';
  bool get toCheck => overdue || state == 'due';
  bool get usable => holderName == null && (state == 'ok' || state == 'due');
}

typedef PpeStockLine = ({String siteId, String? siteName, String item, String size, int quantity, bool low, int toOrder});

class PpeOverview {
  PpeOverview.fromJson(Map<String, dynamic> j)
      : stock = [
          for (final s in (j['stock'] as List? ?? const []).cast<Map<String, dynamic>>())
            (
              siteId: s['siteId'] as String,
              siteName: s['siteName'] as String?,
              item: s['item'] as String,
              size: s['size'] as String? ?? '',
              quantity: (s['quantity'] as num).toInt(),
              low: s['low'] == true,
              toOrder: (s['toOrder'] as num?)?.toInt() ?? 0,
            ),
        ],
        units = (j['units'] as List? ?? const []).map((u) => PpeUnit.fromJson(u as Map<String, dynamic>)).toList(),
        issues = (j['issues'] as List? ?? const []).map((i) => PpeIssue.fromJson(i as Map<String, dynamic>)).toList();

  final List<PpeStockLine> stock;
  final List<PpeUnit> units;
  final List<PpeIssue> issues;

  int inStock(String siteId, String item, String size) =>
      stock.where((s) => s.siteId == siteId && s.item == item && s.size == size).fold(0, (n, s) => n + s.quantity);
}

/// Gère le stock de ce site : même règle que le serveur.
bool managesPpe(User? u, String siteId) =>
    u?.role == Role.hseManager || (u?.role == Role.supervisor && (u!.siteIds.isEmpty || u.siteIds.contains(siteId)));

class PpeRepository {
  PpeRepository(this.api);
  final ApiClient api;

  Future<List<PpeItem>> catalog() async =>
      ((await api.get('/ppe/catalog'))['items'] as List? ?? const []).map((j) => PpeItem.fromJson(j as Map<String, dynamic>)).toList();

  Future<List<PpeIssue>> mine() async => (await OfflineCache.instance.through('ppe', () => api.getList('/ppe/mine'))).map((j) => PpeIssue.fromJson(j as Map<String, dynamic>)).toList();
  Future<PpeOverview> overview() async => PpeOverview.fromJson(await api.get('/ppe/overview'));

  Future<PpeIssue> request(Map<String, dynamic> body) async => PpeIssue.fromJson(await api.post('/ppe/requests', body));
  Future<PpeIssue> cancel(String id) async => PpeIssue.fromJson(await api.post('/ppe/requests/$id/cancel', const {}));
  Future<PpeIssue> refuse(String id, String reason) async => PpeIssue.fromJson(await api.post('/ppe/requests/$id/refuse', {'reason': reason}));
  Future<PpeIssue> confirm(String id) async => PpeIssue.fromJson(await api.post('/ppe/issues/$id/confirm', const {}));

  /// Répond à une demande ; [size] et [quantity] peuvent différer de ce qui a été demandé.
  Future<PpeIssue> give(String requestId, {String? size, int? quantity, String? unitId}) async => PpeIssue.fromJson(await api.post('/ppe/issues', {
        'requestId': requestId,
        if (size != null && size.isNotEmpty) 'size': size,
        if (quantity != null) 'quantity': quantity,
        if (unitId != null) 'unitId': unitId,
      }));

  Future<PpeUnit> check(String unitId, {required bool ok, String comment = ''}) async =>
      PpeUnit.fromJson(await api.post('/ppe/units/$unitId/checks', {'ok': ok, if (comment.isNotEmpty) 'comment': comment}));
}
