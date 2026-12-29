import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/i18n.dart';
import '../../core/offline_cache.dart';
import '../../core/theme.dart';
import '../permits/permit.dart' show number;

enum Hazard { heat, wind, sand }

extension HazardX on Hazard {
  static Hazard parse(String? v) => Hazard.values.firstWhere((h) => h.name == v, orElse: () => Hazard.heat);

  String get label => tr(switch (this) { Hazard.heat => 'Chaleur', Hazard.wind => 'Vent', Hazard.sand => 'Sable' });
  IconData get icon => switch (this) { Hazard.heat => Icons.thermostat_rounded, Hazard.wind => Icons.air_rounded, Hazard.sand => Icons.grain_rounded };
}

/// 0 rien à signaler, 1 attention, 2 alerte, 3 danger.
String levelLabel(int level) => tr(const ['Rien à signaler', 'Attention', 'Alerte', 'Danger'][level]);
Color levelColor(int level) => [SafeLensColors.teal, SafeLensColors.amber, SafeLensColors.orange, SafeLensColors.red][level];

/// Fond et texte lisible d'un niveau ; le danger est en rouge plein.
({Color back, Color text}) levelTone(int level) {
  if (level == 3) return (back: const Color(0xFFD92D45), text: Colors.white);
  final back = [SafeLensColors.softTeal, SafeLensColors.softAmber, SafeLensColors.softOrange][level];
  return (back: back, text: SafeLensColors.readable(levelColor(level), on: back));
}

double _d(Object? v) => (v as num?)?.toDouble() ?? 0;
int _i(Object? v) => (v as num?)?.toInt() ?? 0;
DateTime _t(Object? v) => DateTime.parse(v as String).toLocal();
List<Map<String, dynamic>> _maps(Object? v) => ((v as List?) ?? const []).cast<Map<String, dynamic>>();

/// Un danger pendant une journée ou un travail.
class Episode {
  Episode.fromJson(Map<String, dynamic> j)
      : hazard = HazardX.parse(j['hazard'] as String?),
        level = _i(j['level']).clamp(0, 3),
        from = _t(j['from']),
        to = _t(j['to']),
        worstFrom = _t(j['worstFrom'] ?? j['from']),
        worstTo = _t(j['worstTo'] ?? j['to']),
        peak = _d(j['peak']),
        work = (j['work'] as num?)?.toInt(),
        storm = j['storm'] == true,
        stop = j['effect'] == 'stop';

  final Hazard hazard;
  final int level;
  final DateTime from, to, worstFrom, worstTo;

  /// °C, km/h, ou visibilité en km.
  final double peak;

  /// Minutes de travail modéré par heure, au pire moment.
  final int? work;
  final bool storm;

  /// Ce travail doit s'arrêter (seulement pour un permis).
  final bool stop;

  String get title => tr(switch (hazard) {
        Hazard.heat => level == 3 ? 'Chaleur dangereuse' : level == 2 ? 'Forte chaleur' : 'Chaleur',
        Hazard.wind => level == 3 ? 'Vent très violent' : 'Vent fort',
        Hazard.sand => storm ? 'Tempête de sable' : 'Brume de sable',
      });

  String get peakText => switch (hazard) {
        Hazard.heat => tr('Jusqu’à {0} °C', [number(peak)]),
        Hazard.wind => tr('Rafales jusqu’à {0} km/h', [number(peak)]),
        Hazard.sand => tr('Visibilité réduite à {0} km', [number(peak)]),
      };

  /// Ce que l'équipe doit faire, une consigne par ligne.
  List<String> get advice => switch (hazard) {
        Hazard.heat => level == 1
            ? [tr('Pauses régulières pour les travaux les plus durs.'), tr('Gardez de l’eau à portée de main.')]
            : [
                if (level == 3 && from.isBefore(worstFrom)) tr('Pauses à l’ombre dès {0}.', [hourOf(from)]),
                if (level == 3)
                  tr('Reportez les travaux physiques {0}.', [span(worstFrom, worstTo)])
                else if ((work ?? 0) > 0)
                  tr('Par heure : {0} min de travail, {1} min de pause à l’ombre.', [work!, 60 - work!])
                else
                  tr('Au plus chaud, pas de travail physique au soleil. Pauses fréquentes à l’ombre.'),
                tr('Buvez un verre d’eau toutes les 15 à 20 minutes.'),
                tr('Vertige, nausée ou confusion : à l’ombre tout de suite, et prévenez.'),
              ],
        Hazard.wind => [tr('Pas de levage ni de travail en hauteur.'), if (level == 3) tr('Arrimez ce qui peut s’envoler.')],
        Hazard.sand => [
            tr('Mettez un masque et des lunettes fermées.'),
            if (storm) tr('Pas de levage ni de travail en hauteur.'),
            if (storm) tr('Roulez au pas, phares allumés.'),
            if (level == 3) tr('Restez à l’abri si possible.'),
          ],
      };

  /// Ce que ce danger change pour un permis.
  String get forWork => stop
      ? tr('Travail à arrêter ou à déplacer.')
      : switch (hazard) {
          Hazard.heat => (work ?? 0) > 0 ? tr('Par heure : {0} min de travail, {1} min de pause à l’ombre.', [work!, 60 - work!]) : tr('À faire plus tôt ou plus tard si c’est un travail physique.'),
          Hazard.wind => tr('Arrimez ce qui peut s’envoler.'),
          Hazard.sand => tr('Mettez un masque et des lunettes fermées.'),
        };
}

/// « de 11 h à 17 h ».
String span(DateTime a, DateTime b) {
  if (b.difference(a).inHours >= 23) return tr('toute la journée');
  return tr('de {0} à {1}', [hourOf(a), b.hour == 0 ? tr('minuit') : hourOf(b)]);
}

String hourOf(DateTime d) => AppSettings.instance.lang == AppLang.fr ? '${d.hour} h' : '${'${d.hour}'.padLeft(2, '0')}:00';
bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// « Aujourd’hui », « Demain », « 31/12 ».
String dayName(DateTime d) {
  final now = DateTime.now();
  if (sameDay(d, now)) return tr('Aujourd’hui');
  if (sameDay(d, now.add(const Duration(days: 1)))) return tr('Demain');
  final names = [tr('Lun.'), tr('Mar.'), tr('Mer.'), tr('Jeu.'), tr('Ven.'), tr('Sam.'), tr('Dim.')];
  return '${names[d.weekday - 1]} ${d.day}/${'${d.month}'.padLeft(2, '0')}';
}

class HourWeather {
  HourWeather.fromJson(Map<String, dynamic> j)
      : at = _t(j['at']),
        temp = _d(j['temp']),
        feels = _d(j['feels'] ?? j['temp']),
        humidity = _i(j['humidity']),
        gust = _d(j['gust']),
        visibility = (j['visibility'] as num?)?.toDouble(),
        work = _i(j['work'] is Map ? (j['work'] as Map)['moderate'] : j['work'] ?? 60), // un nombre, avec les anciens serveurs
        levels = {Hazard.heat: _i(j['heat']), Hazard.wind: _i(j['windLevel']), Hazard.sand: _i(j['sand'])};

  final DateTime at;
  final double temp, feels, gust;
  final int humidity, work;
  final double? visibility;
  final Map<Hazard, int> levels;

  int get level => levels.values.fold(0, (a, b) => a > b ? a : b);
  Hazard get worst => Hazard.values.firstWhere((h) => levels[h] == level);
}

class DayWeather {
  DayWeather.fromJson(Map<String, dynamic> j)
      : day = DateTime.parse(j['day'] as String),
        level = _i(j['level']).clamp(0, 3),
        tempMax = _d(j['tempMax']),
        episodes = _maps(j['episodes']).map(Episode.fromJson).toList()..sort((a, b) => b.level - a.level);

  final DateTime day;
  final int level;
  final double tempMax;

  /// Le plus grave d'abord.
  final List<Episode> episodes;
}

class SiteWeather {
  SiteWeather.fromJson(Map<String, dynamic> j)
      : siteId = j['siteId'] as String,
        name = j['siteName'] as String? ?? '',
        office = j['kind'] == 'office',
        now = j['now'] is Map<String, dynamic> ? HourWeather.fromJson(j['now'] as Map<String, dynamic>) : null,
        days = _maps(j['days']).map(DayWeather.fromJson).where((d) => !d.day.isBefore(DateUtils.dateOnly(DateTime.now()))).toList(),
        hours = _maps(j['hours']).map(HourWeather.fromJson).where((h) => h.at.isAfter(DateTime.now().subtract(const Duration(hours: 1)))).toList();

  final String siteId, name;
  final bool office;
  final HourWeather? now;

  /// À partir d'aujourd'hui, même si la copie du téléphone date d'hier.
  final List<DayWeather> days;
  final List<HourWeather> hours;

  int get today => days.isNotEmpty && sameDay(days.first.day, DateTime.now()) ? days.first.level : 0;
}

/// Réponse du serveur, avec l'âge de la prévision et un essai éventuel.
class WeatherInfo<T> {
  WeatherInfo(Map<String, dynamic> j, this.data)
      : updatedAt = j['updatedAt'] is String ? _t(j['updatedAt']) : null,
        windLimit = _i(j['windLimit'] ?? 45),
        replay = (j['replay'] as Map?)?['day'] as String?;

  final T data;
  final DateTime? updatedAt;
  final int windLimit;

  /// Jour passé rejoué pour un essai (« 2026-07-26 »).
  final String? replay;

  /// Au-delà de 12 heures, on ne s'y fie plus.
  bool get old => updatedAt == null || DateTime.now().difference(updatedAt!) > const Duration(hours: 12);
}

typedef Slot = ({DateTime from, DateTime to, bool clear});

class WeatherCheck {
  WeatherCheck.fromJson(Map<String, dynamic> j)
      : known = j['known'] == true,
        risks = _maps(j['risks']).map(Episode.fromJson).toList(),
        better = j['better'] is Map ? (from: _t((j['better'] as Map)['from']), to: _t((j['better'] as Map)['to']), clear: (j['better'] as Map)['clear'] == true) : null;

  /// Faux : créneau au-delà de la prévision.
  final bool known;
  final List<Episode> risks;
  final Slot? better;
}

class WeatherRepository {
  WeatherRepository(this.api);
  final ApiClient api;

  Future<WeatherInfo<List<SiteWeather>>> sites() async {
    final j = await OfflineCache.instance.through('weather', () => api.get('/weather'));
    return WeatherInfo(j, _maps(j['sites']).map(SiteWeather.fromJson).toList());
  }

  Future<WeatherInfo<SiteWeather>> site(String id) async {
    final j = await OfflineCache.instance.through('weather-$id', () => api.get('/weather/sites/$id'));
    return WeatherInfo(j, SiteWeather.fromJson(j));
  }

  Future<WeatherCheck> check(String type, String siteId, DateTime from, DateTime to) async => WeatherCheck.fromJson(
      await api.get('/weather/check?${Uri(queryParameters: {'type': type, 'siteId': siteId, 'from': from.toUtc().toIso8601String(), 'to': to.toUtc().toIso8601String()}).query}'));
}

/// Site à montrer d'abord : parmi [mine] (tous si vide), le plus exposé aujourd'hui.
SiteWeather? siteToWatch(List<SiteWeather> sites, Set<String> mine) {
  final own = sites.where((s) => mine.contains(s.siteId)).toList();
  final list = own.isNotEmpty ? own : sites.where((s) => !s.office).toList();
  if (list.isEmpty) return null;
  return list.reduce((a, b) => b.today > a.today ? b : a);
}
