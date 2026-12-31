import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/i18n.dart';
import '../../core/offline_cache.dart';
import '../../core/theme.dart';
import '../auth/user.dart';
import '../incidents/incident.dart';
import 'site.dart';

/// Repères d'un plan ; vert : secours, rouge : incendie et arrêt, comme les panneaux de sécurité.
enum MarkerKind { assembly, exit, firstAid, shower, extinguisher, stop }

extension MarkerKindX on MarkerKind {
  static MarkerKind? parse(String? v) => switch (v) {
        'assembly' => MarkerKind.assembly,
        'exit' => MarkerKind.exit,
        'first_aid' => MarkerKind.firstAid,
        'shower' => MarkerKind.shower,
        'extinguisher' => MarkerKind.extinguisher,
        'stop' => MarkerKind.stop,
        _ => null,
      };

  String get label => switch (this) {
        MarkerKind.assembly => tr('Point de rassemblement'),
        MarkerKind.exit => tr('Issue de secours'),
        MarkerKind.firstAid => tr('Premiers secours'),
        MarkerKind.shower => tr('Douche de sécurité'),
        MarkerKind.extinguisher => tr('Extincteur'),
        MarkerKind.stop => tr('Arrêt d’urgence'),
      };

  IconData get icon => switch (this) {
        MarkerKind.assembly => Icons.groups_rounded,
        MarkerKind.exit => Icons.directions_run_rounded,
        MarkerKind.firstAid => Icons.add_rounded,
        MarkerKind.shower => Icons.shower_rounded,
        MarkerKind.extinguisher => Icons.fire_extinguisher_rounded,
        MarkerKind.stop => Icons.front_hand_rounded,
      };

  Color get color => this == MarkerKind.extinguisher || this == MarkerKind.stop ? const Color(0xFFC1121F) : const Color(0xFF00843D);
}

typedef PlanMarker = ({MarkerKind kind, String label, Offset at});

/// Plan d'un site : l'image, et la place (de 0 à 1) des zones et des secours.
class SitePlan {
  SitePlan._(this.siteId, this.siteName, this.url, this.size, this.zones, this.markers);

  static SitePlan? parse(Map<String, dynamic> site) {
    final p = site['plan'] as Map<String, dynamic>?;
    if (p == null) return null;
    Offset? at(Map<String, dynamic> j) => j['x'] is num && j['y'] is num ? Offset((j['x'] as num).toDouble(), (j['y'] as num).toDouble()) : null;
    return SitePlan._(
      site['id'] as String,
      site['name'] as String,
      p['url'] as String,
      Size((p['width'] as num).toDouble(), (p['height'] as num).toDouble()),
      [for (final z in _maps(site['zones'])) if (at(z) case final o?) (name: z['name'] as String, at: o)],
      [for (final m in _maps(site['markers'])) if ((MarkerKindX.parse(m['kind'] as String?), at(m)) case (final k?, final o?)) (kind: k, label: m['label'] as String? ?? '', at: o)],
    );
  }

  final String siteId, siteName, url;
  final Size size;
  final List<({String name, Offset at})> zones;
  final List<PlanMarker> markers;

  List<PlanMarker> get exits => [for (final m in markers) if (m.kind == MarkerKind.exit) m];

  String get version => Uri.parse(url).queryParameters['v'] ?? url;
}

List<Map<String, dynamic>> _maps(Object? l) => ((l as List?) ?? const []).cast<Map<String, dynamic>>();
DateTime _date(Object? v) => DateTime.parse(v as String).toLocal();

enum ScoreLevel { good, watch, poor }

extension ScoreLevelX on ScoreLevel {
  String get label => switch (this) { ScoreLevel.good => tr('Bon'), ScoreLevel.watch => tr('À surveiller'), ScoreLevel.poor => tr('À améliorer') };
  Color get back => switch (this) { ScoreLevel.good => SafeLensColors.softTeal, ScoreLevel.watch => SafeLensColors.softAmber, ScoreLevel.poor => SafeLensColors.softRed };
  Color get tone => switch (this) { ScoreLevel.good => SafeLensColors.teal, ScoreLevel.watch => SafeLensColors.amber, ScoreLevel.poor => SafeLensColors.red };
}

ScoreLevel? _level(Object? v) => ScoreLevel.values.where((l) => l.name == v).firstOrNull;

/// Note du mois, et ce qui enlève des points.
class SiteScore {
  SiteScore.fromJson(Map<String, dynamic> j)
      : score = ((j['current'] as Map?)?['score'] as num?)?.toInt(),
        level = _level((j['current'] as Map?)?['level']),
        _facts = {for (final e in (((j['current'] as Map?)?['facts'] as Map?) ?? const {}).entries) if (e.value is num) e.key as String: (e.value as num).toInt()},
        _lost = {for (final p in _maps((j['current'] as Map?)?['parts'])) p['key'] as String: (p['lost'] as num).toInt()},
        trend = [for (final m in _maps(j['trend'])) (label: m['label'] as String, score: (m['score'] as num?)?.toInt(), level: _level(m['level']))];

  final int? score;
  final ScoreLevel? level;
  final Map<String, int> _facts, _lost;
  final List<({String label, int? score, ScoreLevel? level})> trend;

  List<String> get reasons {
    int f(String k) => _facts[k] ?? 0;
    int lost(String k) => _lost[k] ?? 0;
    final grave = f('critical') + f('high'), late = f('inspectionsDue') - f('inspectionsOnTime');
    return [
      if (lost('incidents') > 0) tr('Incidents du mois : {0} grave(s), {1} moyen(s) (−{2})', [grave, f('medium'), lost('incidents')]),
      if (lost('actions') > 0) tr('Actions correctives en retard : {0} (−{1})', [f('lateActions'), lost('actions')]),
      if (lost('inspections') > 0) f('inspectionsDue') > 0 ? tr('Inspections en retard ou pas faites : {0} sur {1} (−{2})', [late, f('inspectionsDue'), lost('inspections')]) : tr('Aucune inspection dans le mois (−{0})', [lost('inspections')]),
    ];
  }
}

/// Tout ce qui se passe sur un site.
class SiteBoard {
  SiteBoard.fromJson(Map<String, dynamic> j)
      : site = Site.fromJson(j['site'] as Map<String, dynamic>),
        plan = SitePlan.parse(j['site'] as Map<String, dynamic>),
        closed = (j['site'] as Map)['active'] == false,
        emergencyId = j['emergencyId'] as String?,
        temp = _num((j['weather'] as Map?)?['now'], 'temp')?.round(),
        weatherLevel = _num((j['weather'] as Map?)?['today'], 'level')?.toInt() ?? 0,
        incidentsOpen = _int(j['incidents'], 'open'),
        incidentsCritical = _int(j['incidents'], 'critical'),
        incidents = [
          for (final i in _maps((j['incidents'] as Map)['items']))
            (id: i['id'] as String, reference: i['reference'] as String, title: i['title'] as String? ?? '', severity: SeverityX.parse(i['severity'] as String?), where: whereText(i['zoneName'] as String?, i['place'] as String? ?? '')),
        ],
        leads = j['actions'] != null,
        actionsLate = _int(j['actions'], 'late'),
        actionsOpen = _int(j['actions'], 'open'),
        actions = [
          for (final a in _maps((j['actions'] as Map?)?['items'])) (id: a['id'] as String, title: a['title'] as String, due: _date(a['dueDate']), late: a['late'] == true, assignee: a['assignee'] as String?, incidentId: a['incidentId'] as String),
        ],
        permitsActive = _int(j['permits'], 'active'),
        permitsWaiting = _int(j['permits'], 'waiting'),
        permitsOverdue = _int(j['permits'], 'overdue'),
        permits = [
          for (final p in _maps((j['permits'] as Map)['items']))
            (id: p['id'] as String, title: p['title'] as String, status: p['status'] as String, overdue: p['overdue'] == true, where: whereText(p['zoneName'] as String?, p['place'] as String? ?? ''), from: _date(p['startAt']), to: _date(p['endAt'])),
        ],
        inspections = [for (final i in _maps((j['inspections'] as Map)['items'])) (title: i['title'] as String, due: _date(i['dueDate']), late: i['late'] == true, assignee: i['assignee'] as String?)],
        ppeLow = [for (final p in _maps((j['ppe'] as Map?)?['low'])) (item: p['item'] as String, size: p['size'] as String? ?? '', quantity: (p['quantity'] as num).toInt())],
        inCharge = [for (final p in _maps((j['people'] as Map)['inCharge'])) (name: p['fullName'] as String, role: roleFromApi(p['role'] as String))],
        team = [for (final p in _maps((j['people'] as Map)['team'])) (name: p['fullName'] as String, role: roleFromApi(p['role'] as String))],
        score = j['score'] == null ? null : SiteScore.fromJson(j['score'] as Map<String, dynamic>),
        byZone = [
          for (final z in _maps(j['byZone'])) if (z['zoneId'] != null) (name: z['name'] as String? ?? '', total: (z['total'] as num).toInt(), open: (z['open'] as num).toInt(), serious: (z['serious'] as num).toInt()),
        ];

  static num? _num(Object? j, String k) => (j as Map?)?[k] as num?;
  static int _int(Object? j, String k) => _num(j, k)?.toInt() ?? 0;

  final Site site;
  final SitePlan? plan;

  /// Fermé : reste son historique et ce qui n'est pas fini.
  final bool closed;
  final String? emergencyId;
  final int? temp;
  final int weatherLevel;
  final int incidentsOpen, incidentsCritical, actionsLate, actionsOpen, permitsActive, permitsWaiting, permitsOverdue;
  final List<({String id, String reference, String title, Severity severity, String where})> incidents;

  /// Vue d'un responsable : actions, stock et note en plus.
  final bool leads;
  final List<({String id, String title, DateTime due, bool late, String? assignee, String incidentId})> actions;
  final List<({String id, String title, String status, bool overdue, String where, DateTime from, DateTime to})> permits;
  final List<({String title, DateTime due, bool late, String? assignee})> inspections;
  final List<({String item, String size, int quantity})> ppeLow;
  final List<({String name, Role role})> inCharge, team;
  final SiteScore? score;
  final List<({String name, int total, int open, int serious})> byZone;
}

class SiteBoardRepository {
  SiteBoardRepository(this.api);

  final ApiClient api;

  Future<SiteBoard> board(String id) async => SiteBoard.fromJson(await OfflineCache.instance.through('site-$id', () => api.get('/sites/$id/overview')));

  /// Date de la copie affichée, si le serveur n'a pas répondu.
  Future<DateTime?> staleSince(String id) async => api.online.value ? null : OfflineCache.instance.savedAt('site-$id');

  /// Plan et repères : gardés sur le téléphone, une urgence coupe souvent le réseau.
  Future<SitePlan?> plan(String id) async => SitePlan.parse(await OfflineCache.instance.through('plan-$id', () => api.get('/sites/$id')));

  Future<Uint8List> image(SitePlan p) => OfflineCache.instance.bytes('plan-${p.siteId}', p.version, () => api.bytes(p.url));

  /// Met de côté les plans de mes sites avant d'en avoir besoin. Un échec n'a pas d'importance : on réessaiera.
  Future<void> keep(Iterable<String> ids) async {
    if (!OfflineCache.instance.isOpen) return;
    for (final id in ids) {
      try {
        final p = await plan(id);
        if (p != null) await image(p);
      } catch (_) {}
    }
  }
}
