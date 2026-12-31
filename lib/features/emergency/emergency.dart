import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/api_client.dart';
import '../../core/i18n.dart';
import '../../core/icons.dart';
import '../../core/offline_cache.dart';
import '../../core/theme.dart';
import '../sites/site.dart';
import '../sites/site_board.dart' show PlanMarker;

/// Rouge des urgences et bleu pétrole des exercices : texte blanc lisible dessus.
const emergencyRed = Color(0xFFD92D45);
const drillBlue = Color(0xFF14677C);
const safeGreen = Color(0xFF08755F);

/// Numéros nationaux tunisiens.
const nationalNumbers = [
  (number: '198', label: 'Protection civile', icon: Icons.local_fire_department_rounded),
  (number: '190', label: 'SAMU', icon: Icons.health_and_safety_rounded),
  (number: '193', label: 'Garde nationale', icon: Icons.shield_rounded),
];

/// Position mesurée par le téléphone.
class Fix {
  const Fix(this.lat, this.lng, [this.accuracy]);

  static Fix? parse(Object? j) => j is Map ? Fix((j['lat'] as num).toDouble(), (j['lng'] as num).toDouble(), (j['accuracy'] as num?)?.toDouble()) : null;

  final double lat, lng;
  final double? accuracy;

  Map<String, Object?> toJson() => {'lat': lat, 'lng': lng, if (accuracy != null) 'accuracy': accuracy};

  int metersTo(Fix o) => Geolocator.distanceBetween(lat, lng, o.lat, o.lng).round();
}

typedef Locate = Stream<Fix> Function({bool ask});

/// D'abord la dernière position connue si elle est récente, puis une mesure précise.
Stream<Fix> locateMe({bool ask = true}) async* {
  Fix of(Position p) => Fix(p.latitude, p.longitude, p.accuracy);
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return;
    var allowed = await Geolocator.checkPermission();
    if (allowed == LocationPermission.denied && ask) allowed = await Geolocator.requestPermission();
    if (allowed == LocationPermission.denied || allowed == LocationPermission.deniedForever) return;
    final last = await Geolocator.getLastKnownPosition();
    if (last != null && DateTime.now().difference(last.timestamp) < const Duration(minutes: 10)) yield of(last);
    yield of(await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 25))));
  } catch (_) {} // sans GPS, l'alerte part quand même
}

enum EmergencyKind { unknown, fire, gas, injury, other }

extension EmergencyKindX on EmergencyKind {
  static EmergencyKind parse(String? v) => EmergencyKind.values.firstWhere((k) => k.name == v, orElse: () => EmergencyKind.unknown);

  String get label => switch (this) {
        EmergencyKind.unknown => tr('Danger à préciser'),
        EmergencyKind.fire => tr('Feu'),
        EmergencyKind.gas => tr('Gaz'),
        EmergencyKind.injury => tr('Blessé'),
        EmergencyKind.other => tr('Autre danger'),
      };

  IconData get icon => switch (this) {
        EmergencyKind.unknown => Icons.priority_high_rounded,
        EmergencyKind.fire => Icons.local_fire_department_rounded,
        EmergencyKind.gas => Icons.air_rounded,
        EmergencyKind.injury => Icons.health_and_safety_rounded,
        EmergencyKind.other => Icons.warning_amber_rounded,
      };
}

/// Réponse à l'appel, dans l'ordre d'affichage : d'abord ceux qu'il faut aider ou chercher.
enum PersonStatus { help, waiting, safe, away }

extension PersonStatusX on PersonStatus {
  static PersonStatus? parse(String? v) => PersonStatus.values.where((s) => s.name == v).firstOrNull;

  String get label => switch (this) {
        PersonStatus.help => tr('Besoin d’aide'),
        PersonStatus.waiting => tr('Sans réponse'),
        PersonStatus.safe => tr('En sécurité'),
        PersonStatus.away => tr('Pas sur le site'),
      };

  Color get color => switch (this) {
        PersonStatus.help => SafeLensColors.red,
        PersonStatus.waiting => SafeLensColors.amber,
        PersonStatus.safe => SafeLensColors.teal,
        PersonStatus.away => SafeLensColors.sky,
      };

  IconData get icon => switch (this) {
        PersonStatus.help => Icons.priority_high_rounded,
        PersonStatus.waiting => Icons.hourglass_empty_rounded,
        PersonStatus.safe => Icons.check_rounded,
        PersonStatus.away => Icons.logout_rounded,
      };
}

class RollCallPerson {
  RollCallPerson.fromJson(Map<String, dynamic> j)
      : id = (j['user'] as Map)['id'] as String,
        name = (j['user'] as Map)['fullName'] as String,
        role = j['role'] as String?,
        status = PersonStatusX.parse(j['status'] as String?) ?? PersonStatus.waiting,
        at = _date(j['at']),
        by = _name(j['by']),
        note = j['note'] as String? ?? '',
        position = Fix.parse(j['position']),
        reachable = j['reachable'] as bool?;

  final String id, name;
  final String? role;
  final PersonStatus status;
  final DateTime? at;
  final String? by;
  final String note;
  final Fix? position;

  /// Son téléphone sonne même DerrickSafe fermé ; seuls les responsables le savent.
  final bool? reachable;
}

class Emergency {
  Emergency.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        reference = j['reference'] as String? ?? '',
        siteId = j['siteId'] as String? ?? '',
        siteName = j['siteName'] as String? ?? '',
        assemblyPoint = j['assemblyPoint'] as String? ?? '',
        phone = j['emergencyPhone'] as String? ?? '',
        drill = j['drill'] == true,
        kind = EmergencyKindX.parse(j['kind'] as String?),
        message = j['message'] as String? ?? '',
        active = j['active'] == true,
        startedBy = _name(j['startedBy']),
        startedById = (j['startedBy'] as Map?)?['id'] as String?,
        startedAt = _date(j['startedAt']) ?? DateTime.now(),
        position = Fix.parse(j['position']),
        counts = {for (final s in PersonStatus.values) s: ((j['counts'] as Map?)?[s.name] as num?)?.toInt() ?? 0},
        total = ((j['counts'] as Map?)?['total'] as num?)?.toInt() ?? 0,
        mine = PersonStatusX.parse(j['mine'] as String?),
        outcome = j['outcome'] as String? ?? '',
        comment = j['comment'] as String? ?? '',
        closedAt = _date(j['closedAt']),
        closedBy = _name(j['closedBy']),
        completeAfter = (j['completeAfter'] as num?)?.toInt(),
        lead = (j['can'] as Map?)?['lead'] == true,
        falseAlarm = (j['can'] as Map?)?['falseAlarm'] == true,
        sos = j['type'] == 'sos',
        auto = j['auto'] == true,
        evacuate = j['evacuate'] as bool? ?? j['type'] != 'sos',
        avoid = [for (final a in (j['avoid'] as List? ?? const []).cast<Map<String, dynamic>>()) (label: a['label'] as String? ?? '', at: Offset((a['x'] as num).toDouble(), (a['y'] as num).toDouble()))],
        people = [for (final p in j['people'] as List? ?? const []) RollCallPerson.fromJson(p as Map<String, dynamic>)];

  final String id, reference, siteId, siteName, assemblyPoint, phone, message, outcome, comment;
  final bool drill, active, lead, falseAlarm;

  /// Quelqu'un a appelé à l'aide ; sinon, un responsable fait évacuer.
  final bool sos;

  /// Lancée après un rapport, sans décision d'un responsable.
  final bool auto;

  /// Tout le monde doit sortir : évacuation, exercice, ou SOS suivi d'une évacuation.
  final bool evacuate;

  /// Issues à ne pas prendre, à leur place sur le plan.
  final List<({String label, Offset at})> avoid;
  final EmergencyKind kind;
  final String? startedBy, startedById, closedBy;
  final DateTime startedAt;
  final DateTime? closedAt;
  final Fix? position;
  final Map<PersonStatus, int> counts;
  final int total;
  final PersonStatus? mine;
  final int? completeAfter;
  final List<RollCallPerson> people;

  bool avoids(PlanMarker m) => avoid.any((a) => (a.at - m.at).distance < 2e-4);

  bool sameExits(Emergency o) => avoid.length == o.avoid.length && avoid.every((a) => o.avoid.any((b) => (a.at - b.at).distance < 2e-4));

  /// L'alarme sonne chez ceux qui doivent sortir et n'ont pas répondu, sauf chez celui qui l'a lancée ;
  /// partie toute seule, elle sonne aussi chez l'auteur du rapport.
  bool ringsFor(String? userId) => active && evacuate && mine == PersonStatus.waiting && (auto || startedById != userId);

  int get answered => total - counts[PersonStatus.waiting]!;
  Color get tone => !active ? SafeLensColors.night : drill ? drillBlue : emergencyRed;
  String get title => drill ? tr('Exercice') : evacuate ? tr('Évacuation') : tr('SOS');
}

DateTime? _date(Object? v) => v is String ? DateTime.parse(v).toLocal() : null;
String? _name(Object? v) => v is Map ? v['fullName'] as String? : null;

/// « 45 s », « 2 min 10 s ».
String spentText(int seconds) => seconds < 60 ? tr('{0} s', [seconds]) : seconds % 60 == 0 ? tr('{0} min', [seconds ~/ 60]) : tr('{0} min {1} s', [seconds ~/ 60, seconds % 60]);

/// Site à prévenir : le plus proche à moins de 50 km, ou un site de la personne s'il est presque aussi proche
/// (les positions des sites sont approximatives) ; sinon son seul site. Même règle que le serveur.
/// [sites] est trié du plus proche au plus loin.
Site? emergencySite(List<Site> sites, Set<String> mine) {
  final near = sites.where((s) => (s.distanceKm ?? double.infinity) <= 50).toList();
  if (near.isEmpty) return mine.length == 1 ? sites.where((s) => mine.contains(s.id)).firstOrNull : null;
  final own = near.where((s) => mine.contains(s.id)).firstOrNull;
  return own != null && own.distanceKm! <= near.first.distanceKm! + 15 ? own : near.first;
}

class EmergencyRepository {
  EmergencyRepository(this.api);

  final ApiClient api;

  Future<List<Emergency>> active() async => [for (final j in await api.getList('/emergencies/active')) Emergency.fromJson(j as Map<String, dynamic>)];

  Future<Emergency> get(String id) async => Emergency.fromJson(await api.get('/emergencies/$id'));

  Future<Emergency> start({required bool sos, String? siteId, Fix? fix, String message = '', bool drill = false, String? clientUuid, List<Offset> avoid = const []}) => _post('', {
        'type': sos ? 'sos' : 'evacuation',
        if (siteId != null) 'siteId': siteId,
        ...?fix?.toJson(),
        if (message.isNotEmpty) 'message': message,
        if (drill) 'drill': true,
        if (clientUuid != null) 'clientUuid': clientUuid,
        if (avoid.isNotEmpty) 'avoid': _spots(avoid),
      });

  Future<Emergency> answer(String id, PersonStatus status, {String note = '', Fix? fix}) =>
      _post('/$id/answer', {'status': status.name, if (note.isNotEmpty) 'note': note, ...?fix?.toJson()});

  Future<Emergency> answerFor(String id, String personId, PersonStatus status) => _post('/$id/people/$personId', {'status': status.name});

  Future<Emergency> position(String id, Fix fix) => _post('/$id/position', fix.toJson());

  Future<Emergency> details(String id, {EmergencyKind? kind, String? message}) =>
      _post('/$id/details', {if (kind != null) 'kind': kind.name, if (message != null) 'message': message});

  Future<Emergency> exits(String id, List<Offset> avoid) => _post('/$id/details', {'avoid': _spots(avoid)});

  static List<Map<String, double>> _spots(List<Offset> l) => [for (final o in l) {'x': o.dx, 'y': o.dy}];

  Future<Emergency> remind(String id) => _post('/$id/remind', null);

  Future<Emergency> close(String id, {required bool falseAlarm, String comment = ''}) =>
      _post('/$id/close', {'outcome': falseAlarm ? 'false_alarm' : 'resolved', if (comment.isNotEmpty) 'comment': comment});

  Future<Emergency> _post(String path, Object? body) async => Emergency.fromJson(await api.post('/emergencies$path', body));
}

/// SOS pas encore reçu par le serveur.
class PendingSos {
  PendingSos({required this.uuid, required this.at, this.siteId, this.siteName, this.fix});

  factory PendingSos.fromJson(Map<String, dynamic> j) => PendingSos(
        uuid: j['uuid'] as String,
        at: DateTime.parse(j['at'] as String),
        siteId: j['siteId'] as String?,
        siteName: j['siteName'] as String?,
        fix: Fix.parse(j['fix']),
      );

  final String uuid;
  final DateTime at;
  String? siteId, siteName;
  Fix? fix;

  /// Le serveur ne sait pas quel site prévenir.
  bool needsSite = false;

  /// Refus du serveur ; null tant que c'est seulement le réseau qui manque.
  String? refused;

  Map<String, Object?> toJson() => {'uuid': uuid, 'at': at.toIso8601String(), 'siteId': siteId, 'siteName': siteName, 'fix': fix?.toJson()};
}

/// Alertes en cours, et ce qui n'a pas pu partir faute de réseau : un SOS et mes réponses sont renvoyés
/// à chaque passage jusqu'à ce que le serveur les reçoive.
class EmergencyCenter extends ChangeNotifier {
  EmergencyCenter(this.repository);

  static const _key = 'sos';

  final EmergencyRepository repository;
  List<Emergency> active = const [];
  PendingSos? pending;
  final _answers = <String, ({PersonStatus status, Fix? fix})>{};

  /// Un SOS vient d'être reçu par le serveur : l'écran ouvert le prend et affiche l'appel.
  Emergency? _sent;

  /// L'écran SOS est ouvert : ne rien afficher par-dessus.
  bool sosOpen = false;
  bool _sending = false, _loading = false, _closed = false;

  /// Alertes dont l'écran est ouvert : il suit la suite de lui-même.
  final open = <String>{};

  /// Réponse choisie mais pas encore reçue par le serveur.
  PersonStatus? unsent(String id) => _answers[id]?.status;

  Emergency? takeSent() {
    final e = _sent;
    _sent = null;
    return e;
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }

  void _changed() {
    if (!_closed) notifyListeners();
  }

  /// SOS resté sur le téléphone quand l'application s'est fermée. Au-delà d'une demi-heure, il ne part plus seul.
  Future<void> restore() async {
    final saved = await OfflineCache.instance.read<Map<String, dynamic>>(_key);
    if (saved == null || pending != null) return;
    final p = PendingSos.fromJson(saved);
    if (DateTime.now().difference(p.at) > const Duration(minutes: 30)) return cancel();
    pending = p;
    _changed();
  }

  Future<void> sos(PendingSos s) async {
    pending = s;
    _changed();
    unawaited(OfflineCache.instance.put(_key, s.toJson()));
    await send();
  }

  Future<void> cancel() async {
    pending = null;
    _changed();
    await OfflineCache.instance.put(_key, null);
  }

  /// Position trouvée après coup : elle accompagne le SOS en attente.
  void improve(Fix fix) {
    if (pending == null) return;
    pending!.fix = fix;
    unawaited(OfflineCache.instance.put(_key, pending!.toJson()));
  }

  void chooseSite(Site s) {
    pending
      ?..siteId = s.id
      ..siteName = s.name
      ..needsSite = false
      ..refused = null;
    _changed();
    unawaited(send());
  }

  Future<void> send() async {
    final p = pending;
    if (p == null || _sending || p.needsSite) return;
    _sending = true;
    try {
      final late = DateTime.now().difference(p.at) > const Duration(minutes: 2);
      final e = await repository.start(
        sos: true,
        siteId: p.siteId,
        fix: p.fix,
        clientUuid: p.uuid,
        message: late ? 'Appel lancé à ${p.at.hour}:${'${p.at.minute}'.padLeft(2, '0')}, sans réseau' : '',
      );
      if (pending != p) return; // annulé pendant l'envoi : l'écran de l'alerte permet de dire « fausse alerte »
      _sent = e;
      active = [e, ...active.where((x) => x.id != e.id)];
      await cancel();
    } catch (e) {
      p.needsSite = e is ApiException && e.code == 'site_needed';
      p.refused = isNetworkError(e) || p.needsSite ? null : errorText(e);
      _changed();
    } finally {
      _sending = false;
    }
  }

  /// Ma réponse à l'appel. Null si elle attend le réseau ; un refus du serveur reste une erreur.
  Future<Emergency?> answer(String id, PersonStatus status, {Fix? fix}) async {
    final a = _answers[id] = (status: status, fix: fix);
    _changed();
    try {
      final e = await repository.answer(id, status, fix: fix);
      if (_answers[id] == a) _answers.remove(id);
      active = [for (final x in active) x.id == id ? e : x];
      _changed();
      return e;
    } catch (e) {
      if (isNetworkError(e)) return null;
      _answers.remove(id);
      _changed();
      rethrow;
    }
  }

  Future<void> refresh() async {
    if (_loading) return;
    _loading = true;
    try {
      if (pending != null) await send();
      for (final e in {..._answers}.entries) {
        await answer(e.key, e.value.status, fix: e.value.fix).then<void>((_) {}, onError: (_) {});
      }
      active = await repository.active();
      _changed();
    } catch (_) {
      // Sans réseau, on garde ce qu'on sait.
    } finally {
      _loading = false;
    }
  }
}

/// Pastille d'un état de l'appel.
class StatusBadge extends StatelessWidget {
  const StatusBadge(this.status, {super.key, this.size = 34});

  final PersonStatus status;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: status.color.withValues(alpha: SafeLensColors.dark ? 0.24 : 0.16), shape: BoxShape.circle),
        child: AppIcon(status.icon, size: size * 0.55, color: SafeLensColors.readable(status.color)),
      );
}
