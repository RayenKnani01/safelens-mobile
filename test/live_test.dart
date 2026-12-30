import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/features/actions/corrective_action.dart';
import 'package:safelens_mobile/features/auth/account_api.dart';
import 'package:safelens_mobile/features/auth/user.dart';
import 'package:safelens_mobile/features/emergency/emergency.dart';
import 'package:safelens_mobile/features/handovers/handovers_screen.dart';
import 'package:safelens_mobile/features/incidents/incident.dart';
import 'package:safelens_mobile/features/inspections/inspection.dart';
import 'package:safelens_mobile/features/notifications/app_notification.dart';
import 'package:safelens_mobile/features/offline/voice_packs.dart';
import 'package:safelens_mobile/features/permits/permit.dart';
import 'package:safelens_mobile/features/ppe/ppe.dart';
import 'package:safelens_mobile/features/sites/site.dart';
import 'package:safelens_mobile/features/sites/site_board.dart';
import 'package:safelens_mobile/features/weather/weather.dart';

/// Lit les vraies réponses du serveur avec le code de l'application. Les autres tests inventent ces réponses :
/// si le serveur change de format, eux ne le voient pas.
///
///     $env:LIVE_SERVER="http://localhost:3000"; flutter test test/live_test.dart
///
/// Lecture seule, avec les comptes de démonstration publics. Sans la variable, le test est ignoré.
final _server = Platform.environment['LIVE_SERVER'];

typedef Json = Map<String, dynamic>;

void main() {
  final http = HttpClient();
  tearDownAll(http.close);

  Future<(int, Object?)> call(String method, String path, {String? token, Object? body}) async {
    final r = await http.openUrl(method, Uri.parse('$_server$path'));
    if (token != null) r.headers.set('Authorization', 'Bearer $token');
    if (body != null) {
      r.headers.contentType = ContentType.json;
      r.write(jsonEncode(body));
    }
    final answer = await r.close();
    final text = await utf8.decodeStream(answer);
    return (answer.statusCode, text.isEmpty ? null : jsonDecode(text));
  }

  for (final email in ['superviseur@safelens.tn', 'hse@safelens.tn', 'direction@safelens.tn']) {
    test('réponses du serveur lues par l’application : $email', skip: _server == null, timeout: const Timeout(Duration(minutes: 3)), () async {
      final (_, login) = await call('POST', '/auth/login', body: {'email': email, 'password': 'Demo@2026'});
      final token = (login as Json)['accessToken'] as String?;
      if (token == null) return markTestSkipped('ce compte demande un code');
      final broken = <String>[], count = <String, int>{};
      final refused = <String>[];

      Future<Object?> get(String path) async {
        final (status, j) = await call('GET', path, token: token);
        if (status == 200) return j;
        refused.add('$path ($status)');
        return null;
      }

      void read(String what, Object? j, void Function(Json j) parse) {
        if (j == null) return;
        final list = j is List ? j : (j is Json && j['items'] is List ? j['items'] as List : [j]);
        for (final x in list) {
          count[what] = (count[what] ?? 0) + 1;
          try {
            parse(x as Json);
          } catch (e, s) {
            broken.add('$what ${(x as Json)['reference'] ?? x['id'] ?? ''} : $e\n    ${'$s'.split('\n').firstWhere((l) => l.contains('safelens_mobile'), orElse: () => '')}');
          }
        }
      }

      List<String> ids(Object? j, [int max = 15]) {
        final list = j is List ? j : (j is Json ? (j['items'] as List? ?? const []) : const []);
        return [for (final x in list.take(max)) (x as Json)['id'] as String];
      }

      read('compte', await get('/auth/me'), User.fromJson);
      read('appareil', await get('/auth/me/sessions'), SessionInfo.fromJson);
      final sites = await get('/sites');
      read('site', sites, Site.fromJson);
      for (final id in ids(sites)) {
        read('page du site', await get('/sites/$id/overview'), SiteBoard.fromJson);
        read('plan du site', await get('/sites/$id'), (j) => j['plan'] == null ? null : SitePlan.parse(j)!.zones.length);
      }
      read('personne', await get('/users/assignees'), Assignee.fromJson);

      final incidents = await get('/incidents?limit=100');
      read('signalement', incidents, (j) {
        final i = Incident.fromJson(j);
        if (j['weather'] != null && i.weather == null) throw StateError('météo illisible');
      });
      for (final id in ids(incidents)) {
        read('signalement ouvert', await get('/incidents/$id'), Incident.fromJson);
        read('action d’un signalement', await get('/incidents/$id/actions'), CorrectiveAction.fromJson);
      }
      final actions = await get('/actions');
      read('action', actions, CorrectiveAction.fromJson);
      for (final id in ids(actions, 5)) {
        read('action ouverte', await get('/actions/$id'), CorrectiveAction.fromJson);
      }
      read('notification', await get('/notifications?app=1'), AppNotification.fromJson);

      final types = await get('/permits/types') as Json?;
      read('type de permis', types?['types'], PermitRule.fromJson);
      for (final state in ['open', 'done']) {
        final permits = await get('/permits?state=$state');
        read('permis', permits, Permit.fromJson);
        for (final id in ids(permits)) {
          read('permis ouvert', await get('/permits/$id'), Permit.fromJson);
        }
      }
      read('EPI du catalogue', await get('/ppe/catalog'), PpeItem.fromJson);
      read('mes EPI', await get('/ppe/mine'), PpeIssue.fromJson);
      final overview = await get('/ppe/overview');
      if (overview != null) read('EPI à traiter', [overview], PpeOverview.fromJson);

      read('check-list', await get('/checklists'), Checklist.fromJson);
      final inspections = await get('/inspections');
      read('inspection', inspections, Inspection.fromJson);
      for (final id in ids(inspections)) {
        read('inspection ouverte', await get('/inspections/$id'), Inspection.fromJson);
      }
      read('passation', await get('/handovers'), Handover.fromJson);
      read('urgence', await get('/emergencies/active'), Emergency.fromJson);
      final past = await get('/emergencies');
      for (final id in ids(past, 5)) {
        read('urgence ouverte', await get('/emergencies/$id'), Emergency.fromJson);
      }

      final weather = await get('/weather') as Json?;
      read('météo d’un site', weather?['sites'], SiteWeather.fromJson);
      final site = ((weather?['sites'] as List?) ?? const []).firstOrNull as Json?;
      if (site != null) {
        final id = site['siteId'] as String, from = DateTime.now().toUtc().add(const Duration(hours: 2));
        read('météo d’un site, heure par heure', await get('/weather/sites/$id'), SiteWeather.fromJson);
        read('météo d’un créneau', await get('/weather/check?type=height&siteId=$id&from=${Uri.encodeQueryComponent(from.toIso8601String())}&to=${Uri.encodeQueryComponent(from.add(const Duration(hours: 6)).toIso8601String())}'), WeatherCheck.fromJson);
      }
      read('langue hors ligne', (await get('/offline/voice') as Json?)?['packs'], VoicePack.fromJson);

      await call('POST', '/auth/logout', token: token);
      // ignore: avoid_print
      print('$email : ${count.entries.map((e) => '${e.key} ${e.value}').join(', ')}${refused.isEmpty ? '' : '\n  non accessibles : ${refused.toSet().join(', ')}'}');
      expect(broken, isEmpty, reason: broken.join('\n'));
    });
  }
}
