import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/offline_cache.dart';
import '../../core/i18n.dart';
import '../../core/image_type.dart';
import '../../core/theme.dart';
import '../weather/weather.dart';

enum PermitStatus { requested, hseReview, approved, active, suspended, expired, handedBack, closed, rejected, cancelled }

PermitStatus _status(String? v) => switch (v) {
      'hse_review' => PermitStatus.hseReview,
      'handed_back' => PermitStatus.handedBack,
      _ => PermitStatus.values.firstWhere((s) => s.name == v, orElse: () => PermitStatus.requested),
    };

extension PermitStatusX on PermitStatus {
  static PermitStatus parse(String? v) => _status(v);

  String get label => tr(switch (this) {
        PermitStatus.requested => 'Attend le superviseur',
        PermitStatus.hseReview => 'Attend le HSE',
        PermitStatus.approved => 'Accordé',
        PermitStatus.active => 'Travail en cours',
        PermitStatus.suspended => 'Suspendu',
        PermitStatus.expired => 'Expiré',
        PermitStatus.handedBack => 'Rendu, à vérifier',
        PermitStatus.closed => 'Clos',
        PermitStatus.rejected => 'Refusé',
        PermitStatus.cancelled => 'Annulé',
      });

  Color get color => switch (this) {
        PermitStatus.requested || PermitStatus.hseReview || PermitStatus.handedBack => SafeLensColors.amber,
        PermitStatus.approved => SafeLensColors.petrol,
        PermitStatus.active => SafeLensColors.teal,
        PermitStatus.suspended || PermitStatus.expired => SafeLensColors.red,
        _ => SafeLensColors.muted,
      };
}

IconData permitIcon(String type) => switch (type) {
      'hot_work' => Icons.local_fire_department_rounded,
      'confined_space' => Icons.sensor_door_rounded,
      'height' => Icons.stairs_rounded,
      'excavation' => Icons.terrain_rounded,
      'electrical' => Icons.bolt_rounded,
      'lifting' => Icons.precision_manufacturing_rounded,
      _ => Icons.build_rounded,
    };

String permitTypeLabel(String type) => tr(switch (type) {
      'hot_work' => 'Travail à chaud',
      'confined_space' => 'Espace confiné',
      'height' => 'Travail en hauteur',
      'excavation' => 'Excavation',
      'electrical' => 'Travail électrique',
      'lifting' => 'Levage',
      _ => 'Travail à froid',
    });

String permitEventLabel(String event) => tr(switch (event) {
      'requested' => 'Permis demandé',
      'supervisor_signed' => 'Signé par le superviseur',
      'hse_signed' => 'Signé par le responsable HSE',
      'rejected' => 'Refusé',
      'cancelled' => 'Annulé',
      'gas_ok' => 'Mesure de gaz conforme',
      'gas_bad' => 'Mesure de gaz hors limites',
      'started' => 'Travail commencé',
      'suspended' => 'Travail arrêté',
      'resumed' => 'Reprise autorisée',
      'expired' => 'Heure de fin dépassée',
      'lapsed' => 'Expiré sans être utilisé',
      'handed_back' => 'Zone rendue',
      'hand_back_refused' => 'Zone refusée, à remettre en état',
      'closed' => 'Permis clos',
      'rescheduled' => 'Horaires changés',
      _ => event,
    });

double _d(Object? v) => (v as num?)?.toDouble() ?? 0;
List<Map<String, dynamic>> _maps(Object? v) => ((v as List?) ?? const []).cast<Map<String, dynamic>>();
String? _name(Object? v) => (v as Map?)?['fullName'] as String?;

/// « 20,9 » en français, « 20.9 » ailleurs, sans zéro inutile.
String number(double v) {
  final s = v == v.roundToDouble() ? '${v.round()}' : '$v';
  return AppSettings.instance.lang == AppLang.fr ? s.replaceAll('.', ',') : s;
}

/// Nombre saisi au clavier : virgule ou point, chiffres latins ou arabes.
double? parseNumber(String text) => double.tryParse(text
    .trim()
    .replaceAllMapped(RegExp('[٠-٩۰-۹]'), (m) => '${m[0]!.codeUnitAt(0) - (m[0]!.codeUnitAt(0) >= 0x6F0 ? 0x6F0 : 0x660)}')
    .replaceAll(RegExp('[,٫]'), '.'));

enum Gas { o2, lel, h2s, co }

extension GasX on Gas {
  String get label => tr(switch (this) { Gas.o2 => 'Oxygène', Gas.lel => 'Gaz inflammable', Gas.h2s => 'H2S', Gas.co => 'Monoxyde de carbone' });
  String get unit => tr(switch (this) { Gas.o2 => '%', Gas.lel => '% de la LIE', _ => 'ppm' });
}

class GasLimits {
  const GasLimits({this.o2Min = 19.5, this.o2Max = 23.5, this.lelMax = 10, this.h2sMax = 10, this.coMax = 35});

  factory GasLimits.fromJson(Map<String, dynamic> j) =>
      GasLimits(o2Min: _d(j['o2Min']), o2Max: _d(j['o2Max']), lelMax: _d(j['lelMax']), h2sMax: _d(j['h2sMax']), coMax: _d(j['coMax']));

  final double o2Min, o2Max, lelMax, h2sMax, coMax;

  /// Même règle que le serveur, pour prévenir pendant la saisie.
  bool ok(Gas g, double v) => switch (g) {
        Gas.o2 => v >= o2Min && v <= o2Max,
        Gas.lel => v < lelMax,
        Gas.h2s => v < h2sMax,
        Gas.co => v < coMax,
      };

  String text(Gas g) => switch (g) {
        Gas.o2 => tr('{0} à {1}', [number(o2Min), number(o2Max)]),
        Gas.lel => tr('moins de {0}', [number(lelMax)]),
        Gas.h2s => tr('moins de {0}', [number(h2sMax)]),
        Gas.co => tr('moins de {0}', [number(coMax)]),
      };
}

class GasTest {
  GasTest.fromJson(Map<String, dynamic> j)
      : values = {for (final g in Gas.values) g: _d(j[g.name])},
        ok = j['ok'] == true,
        at = DateTime.parse(j['at'] as String).toLocal(),
        by = _name(j['by']);

  final Map<Gas, double> values;
  final bool ok;
  final DateTime at;
  final String? by;
}

class Check {
  Check.fromJson(Map<String, dynamic> j)
      : key = j['key'] as String,
        text = tr(j['text'] as String),
        critical = j['critical'] == true,
        value = j['value'] as String? ?? '',
        comment = j['comment'] as String? ?? '';

  final String key;
  final String text;

  /// À faire obligatoirement : « sans objet » n'est pas accepté.
  final bool critical;

  /// '' (pas encore répondu), 'ok' ou 'na'.
  final String value;
  final String comment;
}

typedef CheckAnswers = Map<String, ({bool done, String comment})>;
typedef PermitEvent = ({String event, DateTime at, String? by, String comment});
typedef PermitConflict = ({String id, String reference, String type, String title, String place, bool incompatible});
typedef PermitPhoto = ({String url, bool before});

/// Type de travail et ses exigences, écrits côté serveur.
class PermitRule {
  PermitRule.fromJson(Map<String, dynamic> j)
      : type = j['type'] as String,
        hint = tr(j['hint'] as String? ?? ''),
        gasTest = j['gasTest'] == true,
        hseApproval = j['hseApproval'] == true,
        isolation = j['isolation'] == true;

  final String type;
  final String hint;
  final bool gasTest;
  final bool hseApproval;
  final bool isolation;
}

class Permit {
  Permit.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        reference = j['reference'] as String? ?? '',
        type = j['type'] as String? ?? '',
        title = j['title'] as String? ?? '',
        description = j['description'] as String? ?? '',
        siteId = j['siteId'] as String? ?? '',
        siteName = j['siteName'] as String?,
        zoneName = j['zoneName'] as String?,
        place = j['place'] as String? ?? '',
        startAt = DateTime.parse(j['startAt'] as String).toLocal(),
        endAt = DateTime.parse(j['endAt'] as String).toLocal(),
        requester = _name(j['requester']),
        holder = _name(j['holder']),
        company = j['company'] as String? ?? '',
        workers = ((j['workers'] as List?) ?? const []).cast<String>(),
        isolations = j['isolations'] as String? ?? '',
        status = _status(j['status'] as String?),
        overdue = j['overdue'] == true,
        started = j['startedAt'] != null,
        checks = _maps(j['checks']).map(Check.fromJson).toList(),
        closing = _maps(j['closing']).map(Check.fromJson).toList(),
        needsHse = const {'hot_work', 'confined_space', 'electrical'}.contains(j['type']) || j['hse'] != null,
        gasRequired = j['gasRequired'] == true,
        gasReady = j['gasReady'] == true,
        gasLimits = j['gasLimits'] is Map<String, dynamic> ? GasLimits.fromJson(j['gasLimits'] as Map<String, dynamic>) : const GasLimits(),
        gasTests = _maps(j['gasTests']).map(GasTest.fromJson).toList(),
        events = [
          for (final e in _maps(j['events']))
            (event: e['event'] as String, at: DateTime.parse(e['at'] as String).toLocal(), by: _name(e['by']), comment: trServer(e['comment'] as String? ?? '')),
        ],
        photos = [for (final p in _maps(j['photos'])) (url: p['url'] as String, before: p['stage'] == 'before')],
        conflicts = [
          for (final c in _maps(j['conflicts']))
            (
              id: c['id'] as String,
              reference: c['reference'] as String,
              type: c['type'] as String,
              title: c['title'] as String,
              place: c['place'] as String? ?? '',
              incompatible: c['incompatible'] == true,
            ),
        ],
        incidents = [
          for (final i in _maps(j['openIncidents'])) (id: i['id'] as String, reference: i['reference'] as String, title: i['title'] as String),
        ],
        weather = _maps(j['weather']).map(Episode.fromJson).toList(),
        _can = {for (final e in ((j['can'] as Map?) ?? const {}).entries) if (e.value == true) e.key as String};

  final String id, reference, type, title, description, siteId, place, company, isolations;
  final String? siteName, zoneName, requester, holder;
  final DateTime startAt, endAt;
  final List<String> workers;
  final PermitStatus status;

  /// Commencé, heure de fin dépassée et zone pas encore rendue.
  final bool overdue;
  final bool started;
  final List<Check> checks, closing;
  final bool needsHse, gasRequired, gasReady;
  final GasLimits gasLimits;
  final List<GasTest> gasTests;
  final List<PermitEvent> events;
  final List<PermitPhoto> photos;
  final List<PermitConflict> conflicts;
  final List<({String id, String reference, String title})> incidents;

  /// Chaleur, vent ou sable prévus pendant ce travail.
  final List<Episode> weather;
  final Set<String> _can;

  /// Ce que le serveur permet à la personne connectée : approve, start, suspend…
  bool can(String action) => _can.contains(action);

  /// Ce que la personne connectée doit faire, ou null.
  String? get todo => can('approve')
      ? tr('À signer')
      : can('close')
          ? tr('Zone à vérifier')
          : can('resume')
              ? tr('Reprise à décider')
              : can('start')
                  ? tr('À commencer')
                  : overdue && can('handBack')
                      ? tr('Zone à rendre')
                      : null;

  bool get running => overdue || const {PermitStatus.requested, PermitStatus.hseReview, PermitStatus.approved, PermitStatus.active, PermitStatus.suspended}.contains(status);

  double progress(DateTime now) => (now.difference(startAt).inSeconds / endAt.difference(startAt).inSeconds).clamp(0.0, 1.0);

  /// « encore 2 h 15 », « dépassé de 10 min », « commence dans 1 h ».
  String timeLeft(DateTime now) => !now.isBefore(endAt)
      ? tr('dépassé de {0}', [durationText(now.difference(endAt))])
      : now.isBefore(startAt)
          ? tr('commence dans {0}', [durationText(startAt.difference(now))])
          : tr('encore {0}', [durationText(endAt.difference(now))]);
}

String durationText(Duration d) {
  final m = d.inSeconds < 60 ? 1 : (d.inSeconds / 60).round();
  if (m < 60) return tr('{0} min', [m]);
  return m % 60 == 0 ? tr('{0} h', [m ~/ 60]) : tr('{0} h {1}', [m ~/ 60, '${m % 60}'.padLeft(2, '0')]);
}

String hourText(DateTime d) => '${'${d.hour}'.padLeft(2, '0')}:${'${d.minute}'.padLeft(2, '0')}';
String dayText(DateTime d) => '${'${d.day}'.padLeft(2, '0')}/${'${d.month}'.padLeft(2, '0')}';
String spanText(DateTime a, DateTime b) =>
    '${dayText(a)}, ${hourText(a)} – ${a.day == b.day && a.month == b.month ? '' : '${dayText(b)}, '}${hourText(b)}';

class PermitsRepository {
  PermitsRepository(this.api);
  final ApiClient api;

  Future<({List<PermitRule> types, int maxHours})> rules() async {
    final r = await api.get('/permits/types');
    return (types: _maps(r['types']).map(PermitRule.fromJson).toList(), maxHours: (r['maxHours'] as num?)?.toInt() ?? 12);
  }

  Future<List<Permit>> list({bool done = false}) async =>
      (await OfflineCache.instance.through('permits-${done ? 'done' : 'open'}', () => api.getList('/permits?state=${done ? 'done' : 'open'}'))).map((j) => Permit.fromJson(j as Map<String, dynamic>)).toList();

  Future<Permit> get(String id) async => Permit.fromJson(await api.get('/permits/$id'));
  Future<Permit> create(Map<String, dynamic> body) async => Permit.fromJson(await api.post('/permits', body));

  Future<Permit> _post(String id, String action, Map<String, dynamic> body) async => Permit.fromJson(await api.post('/permits/$id/$action', body));

  Future<Permit> approve(String id, String comment) => _post(id, 'approve', {if (comment.isNotEmpty) 'comment': comment});
  Future<Permit> reject(String id, String reason) => _post(id, 'reject', {'reason': reason});
  Future<Permit> cancel(String id, String comment) => _post(id, 'cancel', {if (comment.isNotEmpty) 'comment': comment});
  Future<Permit> suspend(String id, String reason) => _post(id, 'suspend', {'reason': reason});
  Future<Permit> resume(String id, String comment) => _post(id, 'resume', {if (comment.isNotEmpty) 'comment': comment});
  Future<Permit> reschedule(String id, DateTime from, DateTime to, String comment) => _post(
      id, 'reschedule', {'startAt': from.toUtc().toIso8601String(), 'endAt': to.toUtc().toIso8601String(), if (comment.isNotEmpty) 'comment': comment});
  Future<Permit> gasTest(String id, Map<Gas, double> v) => _post(id, 'gas-tests', {for (final e in v.entries) e.key.name: e.value});
  Future<Permit> start(String id, CheckAnswers a) => _post(id, 'start', {'checks': _answers(a)});
  Future<Permit> handBack(String id, CheckAnswers a) => _post(id, 'hand-back', {'checks': _answers(a)});
  Future<Permit> close(String id, {required bool accepted, String comment = ''}) =>
      _post(id, 'close', {'accepted': accepted, if (comment.isNotEmpty) 'comment': comment});

  Future<void> addPhoto(String id, String path, {required bool before}) => api.upload('/permits/$id/photos', path,
      filename: before ? 'avant.jpg' : 'apres.jpg', contentType: imageType(path), fields: {'stage': before ? 'before' : 'after'});

  static List<Map<String, dynamic>> _answers(CheckAnswers a) => [
        for (final e in a.entries) {'key': e.key, 'value': e.value.done ? 'ok' : 'na', if (e.value.comment.isNotEmpty) 'comment': e.value.comment},
      ];
}
