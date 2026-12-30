import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/core/api_client.dart';
import 'package:safelens_mobile/core/i18n.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/core/token_storage.dart';
import 'package:safelens_mobile/features/auth/auth_controller.dart';
import 'package:safelens_mobile/features/home/home_screen.dart';
import 'package:safelens_mobile/features/incidents/incident.dart';
import 'package:safelens_mobile/features/incidents/incident_detail_screen.dart';
import 'package:safelens_mobile/features/incidents/incidents_repository.dart';
import 'package:safelens_mobile/features/permits/permit.dart';
import 'package:safelens_mobile/features/permits/permit_detail_screen.dart';
import 'package:safelens_mobile/features/permits/permit_form_screen.dart';
import 'package:safelens_mobile/features/permits/permits_screen.dart';
import 'package:safelens_mobile/features/sites/site.dart';
import 'package:safelens_mobile/features/weather/weather.dart';
import 'package:safelens_mobile/features/weather/weather_screen.dart';

import 'emergency_test.dart' show person;
import 'incidents_test.dart' show incidentJson;
import 'permits_test.dart' show permitJson;

/// Aujourd'hui (ou dans [day] jours) à [h] heures.
DateTime at(int h, [int day = 0]) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day + day, h);
}

String _iso(DateTime d) => d.toUtc().toIso8601String();
String _day(int d) => at(0, d).toIso8601String().substring(0, 10);

Map<String, dynamic> episodeJson(String hazard, int level, {int day = 0, int from = 11, int to = 17, double? peak, int? work, bool storm = false, String? effect}) => {
      'hazard': hazard,
      'level': level,
      'from': _iso(at(from, day)),
      'to': _iso(at(to, day)),
      'worstFrom': _iso(at(from + 1, day)),
      'worstTo': _iso(at(to - 1, day)),
      'peak': peak ?? const {'heat': 43.0, 'wind': 58.0, 'sand': 1.2}[hazard],
      'work': work,
      'storm': storm,
      if (effect != null) 'effect': effect,
    };

Map<String, dynamic> dayJson(int d, double max, [List<Map<String, dynamic>> episodes = const []]) =>
    {'day': _day(d), 'level': episodes.fold<int>(0, (a, e) => (e['level'] as int) > a ? e['level'] as int : a), 'tempMax': max, 'gustMax': 30, 'episodes': episodes};

Map<String, dynamic> hourJson(int h, double temp, {int day = 0, int heat = 0, int wind = 0, int sand = 0, double gust = 24, double? visibility, int work = 60}) => {
      'at': _iso(at(h, day)), 'temp': temp, 'feels': temp + 1, 'humidity': 14, 'wind': gust / 2, 'gust': gust, 'cloud': 5, 'day': true, 'dust': 60,
      'heat': heat, 'windLevel': wind, 'sand': sand, 'visibility': visibility, 'storm': false, 'work': {'light': 60, 'moderate': work, 'heavy': 0},
    };

/// Une semaine d'été à El Borma : chaleur dangereuse aujourd'hui, sable demain, calme ensuite.
Map<String, dynamic> siteWeatherJson({String id = 's1', String name = 'Champ d’El Borma', String kind = 'field', int level = 3}) => {
      'siteId': id, 'siteName': name, 'kind': kind,
      'now': {...hourJson(DateTime.now().hour, level == 0 ? 27 : 42, heat: level, work: 15)},
      'days': [
        dayJson(0, level == 0 ? 28 : 45, [if (level > 0) episodeJson('heat', level, peak: level == 3 ? 45 : 37, work: level == 3 ? 0 : 30)]),
        dayJson(1, 39, [episodeJson('wind', 2, day: 1, from: 13, to: 19), episodeJson('sand', 3, day: 1, from: 14, to: 18, storm: true)]),
        dayJson(2, 31),
      ],
      'hours': [
        for (var h = 0; h < 24; h++) hourJson(h, 26 + (h > 8 && h < 20 ? 12 : 0), day: 1, heat: h > 10 && h < 18 ? 2 : 0, wind: h > 18 ? 2 : 0, gust: h > 12 ? 58 : 20),
      ],
    };

/// Serveur simulé : la météo, un permis et un signalement.
class WeatherApi extends ApiClient {
  WeatherApi({List<Map<String, dynamic>>? sites, this.permit, this.check, this.replay, DateTime? updated})
      : sites = sites ?? [siteWeatherJson(), siteWeatherJson(id: 's2', name: 'Terminal de La Skhira', level: 0)],
        updated = updated ?? DateTime.now(),
        super(tokens: TokenStorage());

  final List<Map<String, dynamic>> sites;
  final DateTime updated;
  final String? replay;
  Map<String, dynamic>? permit;
  Map<String, dynamic>? check;
  bool down = false;
  final asked = <String>[];
  final posts = <(String, Map<String, dynamic>)>[];

  Map<String, dynamic> get _head => {'enabled': true, 'updatedAt': _iso(updated), 'fresh': true, 'replay': replay == null ? null : {'day': replay}, 'windLimit': 45, 'windStop': 72};

  @override
  Future<Map<String, String>> authHeaders() async => {};

  @override
  Future<Map<String, dynamic>> get(String path) async {
    if (down) throw ApiException('Serveur injoignable');
    asked.add(path);
    if (path == '/weather') return {..._head, 'sites': sites};
    if (path.startsWith('/weather/sites/')) return {..._head, ...sites.firstWhere((s) => s['siteId'] == path.split('/').last), 'permits': []};
    if (path.startsWith('/weather/check')) return check ?? {'known': true, 'until': null, 'risks': [], 'better': null};
    if (path == '/permits/types') {
      return {
        'maxHours': 12,
        'types': [
          {'type': 'height', 'hint': 'Échafaudage, nacelle, toiture, derrick', 'gasTest': false, 'hseApproval': false, 'isolation': false},
        ],
      };
    }
    if (path.startsWith('/permits/')) return permit!;
    return {'items': [], 'unread': 0};
  }

  @override
  Future<List<dynamic>> getList(String path) async => path.startsWith('/sites')
      ? [
          {'id': 's1', 'name': 'Champ d’El Borma', 'kind': 'field'},
        ]
      : path.startsWith('/permits')
          ? [if (permit != null) permit]
          : [];

  @override
  Future<Map<String, dynamic>> post(String path, Object? body) async {
    posts.add((path, {...?(body as Map<String, dynamic>?)}));
    return permit ?? {};
  }
}

class WeatherReports extends IncidentsRepository {
  WeatherReports(super.api, [this.one]);
  final Map<String, dynamic>? one;

  @override
  Future<List<Incident>> mine() async => [];
  @override
  Future<Incident> get(String id) async => Incident.fromJson(one!);
}

void main() {
  setUp(AppSettings.instance.reset);
  tearDown(() {
    AppSettings.instance.reset();
    SafeLensColors.dark = false;
  });

  Future<void> wait(WidgetTester t, [int n = 10]) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(WidgetTester t, Widget screen, {double height = 1900}) async {
    t.view
      ..physicalSize = Size(412 * 2, height * 2)
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: SafeLensTheme.light, home: screen));
    await wait(t);
  }

  WeatherScreen screen(WeatherApi api, {String? site, Set<String> mine = const {'s1', 's2'}}) => WeatherScreen(repository: WeatherRepository(api), siteId: site, mySites: mine);

  testWidgets('météo : le site le plus exposé, avec ce qu’il faut faire', (t) async {
    final api = WeatherApi();
    await open(t, screen(api));
    expect(find.text('Champ d’El Borma'), findsWidgets);
    expect(find.text('Chaleur dangereuse de 11 h à 17 h'), findsOneWidget);
    expect(find.text('Jusqu’à 45 °C'), findsOneWidget);
    expect(find.text('Pauses à l’ombre dès 11 h.'), findsOneWidget);
    expect(find.text('Reportez les travaux physiques de 12 h à 16 h.'), findsOneWidget);
    expect(find.textContaining('toutes les 15 à 20 minutes'), findsOneWidget);
    expect(find.textContaining('Open-Meteo.com'), findsOneWidget);
    // Un autre jour : le plus grave d'abord.
    await t.tap(find.byKey(const Key('day-1')));
    await wait(t);
    expect(find.text('Tempête de sable de 14 h à 18 h'), findsOneWidget);
    expect(find.text('Pas de levage ni de travail en hauteur.'), findsWidgets);
    expect(t.getTopLeft(find.byKey(const Key('episode-sand'))).dy, lessThan(t.getTopLeft(find.byKey(const Key('episode-wind'))).dy));
    expect(find.text('Heure par heure'), findsOneWidget);
    // Aucune case vide : les heures calmes (5 h à 10 h, puis 18 h) portent une coche.
    final row = find.ancestor(of: find.text('km/h').first, matching: find.byType(SingleChildScrollView)).first;
    expect(find.descendant(of: row, matching: find.byIcon(Icons.check_rounded)), findsNWidgets(7));
    // Un autre site.
    await t.tap(find.byKey(const Key('tab-s2')));
    await wait(t);
    expect(api.asked.last, '/weather/sites/s2');
    expect(find.text('Rien à signaler : ni forte chaleur, ni vent, ni sable.'), findsOneWidget);
  });

  testWidgets('météo : pauses par heure en forte chaleur', (t) async {
    await open(t, screen(WeatherApi(sites: [siteWeatherJson(level: 2)])));
    expect(find.text('Par heure : 30 min de travail, 30 min de pause à l’ombre.'), findsOneWidget);
  });

  testWidgets('météo : une prévision trop vieille n’est pas présentée comme sûre', (t) async {
    await open(t, screen(WeatherApi(updated: DateTime.now().subtract(const Duration(hours: 20)))));
    expect(find.text('Prévision trop ancienne : fiez-vous à la météo sur place.'), findsOneWidget);
    expect(find.text('Maintenant'), findsNothing);
  });

  testWidgets('météo : un essai est annoncé, une panne se réessaie', (t) async {
    final api = WeatherApi(replay: '2026-07-26')..down = true;
    await open(t, screen(api));
    expect(find.text('Serveur injoignable'), findsOneWidget);
    api.down = false;
    await t.tap(find.text('Réessayer'));
    await wait(t);
    expect(find.textContaining('Essai : météo du 26/07'), findsOneWidget);
  });

  testWidgets('accueil : la carte montre le danger et ouvre le site', (t) async {
    final api = WeatherApi();
    await open(t, HomeScreen(auth: AuthController(api)..user = person(sites: const {'s1', 's2'}), repository: WeatherReports(api), syncEvery: const Duration(days: 1)));
    await wait(t);
    expect(find.text('Chaleur dangereuse de 11 h à 17 h'), findsOneWidget);
    await t.tap(find.byKey(const Key('weather-card')));
    await wait(t, 15);
    expect(find.byType(WeatherScreen), findsOneWidget);
    expect(api.asked, contains('/weather/sites/s1'));
  });

  testWidgets('accueil : rien ne change si la météo n’est pas disponible', (t) async {
    final api = WeatherApi(updated: DateTime.now().subtract(const Duration(days: 2)));
    await open(t, HomeScreen(auth: AuthController(api)..user = person(), repository: WeatherReports(api), syncEvery: const Duration(days: 1)));
    expect(find.byKey(const Key('weather-card')), findsNothing);
  });

  final gusts = episodeJson('wind', 2, from: 13, to: 19, effect: 'stop');

  testWidgets('permis : le vent est signalé et le travail se déplace', (t) async {
    final api = WeatherApi(permit: permitJson(type: 'height', title: 'Peinture du bac', can: ['start', 'reschedule'], weather: [gusts]));
    final from = at(6, 1), to = at(10, 1);
    api.check = {
      'known': true, 'until': null, 'risks': [gusts],
      'better': {'from': _iso(from), 'to': _iso(to), 'clear': true},
    };
    await open(t, PermitDetailScreen(repository: PermitsRepository(api), permitId: 'p1'));
    expect(find.text('Météo dangereuse prévue : ce travail ne doit pas se faire à ces horaires'), findsOneWidget);
    expect(find.textContaining('Rafales jusqu’à 58 km/h. Travail à arrêter ou à déplacer.'), findsOneWidget);
    await t.tap(find.byKey(const Key('move')));
    await wait(t);
    expect(api.asked.last, startsWith('/weather/check?type=height&siteId=s1&from='));
    await t.tap(find.byKey(const Key('better-slot')));
    await wait(t);
    await t.enterText(find.byKey(const Key('move-comment')), 'Vent l’après-midi');
    await t.tap(find.byKey(const Key('move-send')));
    await wait(t);
    expect(api.posts.single.$1, '/permits/p1/reschedule');
    expect(api.posts.single.$2, {'startAt': _iso(from), 'endAt': _iso(to), 'comment': 'Vent l’après-midi'});
    expect(find.byKey(const Key('move-send')), findsNothing);
  });

  testWidgets('permis : sans le droit de changer les horaires, pas de bouton', (t) async {
    await open(t, PermitDetailScreen(repository: PermitsRepository(WeatherApi(permit: permitJson(type: 'height', weather: [gusts]))), permitId: 'p1'));
    expect(find.byKey(const Key('work-weather')), findsOneWidget);
    expect(find.byKey(const Key('move')), findsNothing);
  });

  testWidgets('permis : la liste et la demande préviennent aussi', (t) async {
    final api = WeatherApi(permit: permitJson(type: 'height', status: 'active', weather: [gusts]));
    await open(t, PermitsScreen(repository: PermitsRepository(api)));
    expect(find.text('Vent fort de 13 h à 19 h'), findsOneWidget);
    final from = at(6, 1);
    api.check = {
      'known': true, 'until': null, 'risks': [gusts],
      'better': {'from': _iso(from), 'to': _iso(at(10, 1)), 'clear': false},
    };
    await open(t, PermitFormScreen(repository: PermitsRepository(api), sites: SitesRepository(api), mySites: const {'s1'}, showMap: false));
    await t.tap(find.byKey(const Key('type-height')));
    await wait(t);
    expect(find.textContaining('Créneau moins risqué'), findsOneWidget);
    api.check = null; // le créneau proposé convient
    await t.ensureVisible(find.byKey(const Key('better-slot')));
    await t.tap(find.byKey(const Key('better-slot')));
    await wait(t);
    expect(find.text('Météo : rien de gênant pour ce travail.'), findsOneWidget);
    expect(find.text('${dayText(from)}, 06:00'), findsOneWidget);
  });

  /// Météo gardée avec un signalement, telle que le serveur l'envoie : moins de champs que celle d'un site.
  Map<String, dynamic> kept(Object work) => {'at': _iso(at(14)), 'temp': 41.6, 'humidity': 14, 'wind': 16.0, 'gust': 33.0, 'dust': null, 'heat': 3, 'windLevel': 0, 'sand': 0, 'work': work};

  test('signalement : météo lue avec le format actuel et l’ancien ; illisible, elle ne bloque pas le rapport', () {
    Incident read(Object? w) => Incident.fromJson({...incidentJson(), 'weather': w});
    expect(read(kept({'moderate': 15})).weather!.work, 15);
    expect(read(kept(15)).weather!.work, 15); // ancien serveur : c'est ce qui empêchait d'envoyer
    expect(read(null).weather, isNull);
    expect(read({...kept(15), 'temp': 'chaud'}).weather, isNull);
    expect(read({...kept(15), 'temp': 'chaud'}).reference, isNotEmpty);
  });

  test('une erreur de programme ne s’affiche jamais telle quelle', () {
    Object? caught;
    try {
      (15 as dynamic) as Map;
    } catch (e) {
      caught = e;
    }
    expect(errorText(caught!), startsWith('L’application n’a pas compris'));
    expect(errorText(ApiException('Site inconnu')), 'Site inconnu');
  });

  testWidgets('signalement : la météo du moment est gardée', (t) async {
    final json = {...incidentJson(), 'weather': kept({'moderate': 15})};
    final api = WeatherApi();
    await open(t, IncidentDetailScreen(repository: WeatherReports(api, json), incidentId: 'i1'));
    expect(find.text('Météo à ce moment'), findsOneWidget);
    expect(find.text('41,6 °C · rafales 33 km/h'), findsOneWidget);
  });

  testWidgets('petit écran, texte agrandi, trois langues : rien ne déborde', (t) async {
    for (final (lang, title) in [(AppLang.fr, 'Météo du site'), (AppLang.en, 'Site weather'), (AppLang.ar, 'طقس الموقع')]) {
      AppSettings.instance.setLang(lang).ignore();
      t.view
        ..physicalSize = const Size(320 * 2, 640 * 2)
        ..devicePixelRatio = 2;
      addTearDown(t.view.reset);
      Widget wrap(Widget child) => MaterialApp(
          key: UniqueKey(),
          theme: SafeLensTheme.light,
          home: Directionality(
              textDirection: lang.rtl ? TextDirection.rtl : TextDirection.ltr,
              child: MediaQuery(data: const MediaQueryData(size: Size(320, 640), textScaler: TextScaler.linear(1.3)), child: child)));
      await t.pumpWidget(wrap(screen(WeatherApi())));
      await wait(t);
      expect(find.text(title), findsWidgets);
      await t.drag(find.byType(Scrollable).first, const Offset(0, -900));
      await wait(t);
      expect(t.takeException(), isNull);
      final api = WeatherApi(permit: permitJson(type: 'height', can: ['reschedule'], weather: [gusts, episodeJson('sand', 3, storm: true, effect: 'stop')]));
      await t.pumpWidget(wrap(PermitDetailScreen(repository: PermitsRepository(api), permitId: 'p1')));
      await wait(t);
      expect(t.takeException(), isNull);
      await t.pumpWidget(wrap(PermitsScreen(repository: PermitsRepository(api))));
      await wait(t);
      expect(t.takeException(), isNull);
    }
  });

  test('sites : le plus exposé parmi les miens, sinon parmi les sites de terrain', () {
    SiteWeather s(String id, int level, {String kind = 'field'}) => SiteWeather.fromJson(siteWeatherJson(id: id, level: level, kind: kind));
    final all = [s('a', 0), s('b', 3), s('c', 2), s('o', 3, kind: 'office')];
    expect(siteToWatch(all, {'a', 'c'})!.siteId, 'c');
    expect(siteToWatch(all, {})!.siteId, 'b');
    expect(siteToWatch([], {}), isNull);
  });
}
