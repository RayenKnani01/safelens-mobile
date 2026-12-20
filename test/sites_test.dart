import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/core/api_client.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/core/token_storage.dart';
import 'package:safelens_mobile/features/incidents/incidents_repository.dart';
import 'package:safelens_mobile/features/sites/site.dart';
import 'package:safelens_mobile/features/sites/site_picker_screen.dart';

class FakeSites extends SitesRepository {
  FakeSites() : super(ApiClient(tokens: TokenStorage()));

  final calls = <String>[];

  @override
  Future<List<Site>> list({double? lat, double? lng}) async {
    calls.add('$lat,$lng');
    return [
      Site.fromJson({'id': 's1', 'name': 'Champ de Sidi El Itayem', 'code': 'SEI', 'kind': 'field', 'location': 'Sfax', 'lat': 34.9, 'lng': 10.58, 'distanceKm': 24.6}),
      Site.fromJson({'id': 's2', 'name': 'Champ de Miskar (offshore)', 'code': 'MSK', 'kind': 'offshore', 'location': 'Golfe de Gabès', 'lat': 34.47, 'lng': 11.8, 'distanceKm': 98}),
    ];
  }
}

void main() {
  test('site JSON: kind, distance label, approximate flag', () {
    final s = Site.fromJson({'id': 'x', 'name': 'Terminal de La Skhira', 'kind': 'terminal', 'lat': 34.3, 'lng': 10.1, 'distanceKm': 4.25, 'approximate': true});
    expect(s.kind, SiteKind.terminal);
    expect(s.kind.label, 'Terminal');
    expect(s.distanceLabel, '4.3 km');
    expect(Site.fromJson({'id': 'y', 'name': 'Y', 'kind': 'nope'}).kind, SiteKind.field);
    expect(Site.fromJson({'id': 'y', 'name': 'Y', 'distanceKm': 0.4}).distanceLabel, 'sur place');
  });

  test('the draft sends the chosen site', () {
    final d = IncidentDraft(clientUuid: 'u')..siteId = 's1';
    expect(d.toCreateJson()['siteId'], 's1');
    expect(d.toFieldsJson()['siteId'], 's1');
    expect(IncidentDraft(clientUuid: 'v').toCreateJson().containsKey('siteId'), isFalse);
  });

  testWidgets('lists sites nearest first, filters by search, and returns the chosen one', (t) async {
    final repo = FakeSites();
    Site? chosen;
    await t.pumpWidget(MaterialApp(
      theme: SafeLensTheme.light,
      home: Builder(
        builder: (ctx) => Scaffold(
          body: TextButton(
            onPressed: () async => chosen = await Navigator.push<Site>(
              ctx,
              MaterialPageRoute(builder: (_) => SitePickerScreen(repository: repo, lat: 34.74, lng: 10.76, showMap: false)),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pump(const Duration(seconds: 1)); // transition
    await t.pump(); // liste chargée
    await t.pump(const Duration(seconds: 1)); // animations d'entrée
    expect(repo.calls, ['34.74,10.76']);
    expect(find.text('Champ de Sidi El Itayem'), findsOneWidget);
    expect(find.text('25 km'), findsOneWidget);

    await t.enterText(find.byKey(const Key('site-search')), 'gabès');
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Champ de Sidi El Itayem'), findsNothing);

    await t.tap(find.text('Champ de Miskar (offshore)'));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byKey(const Key('site-choose')));
    await t.pump(const Duration(seconds: 1));
    expect(chosen?.id, 's2');
  });
}
