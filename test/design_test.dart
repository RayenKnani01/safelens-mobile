import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/core/api_client.dart';
import 'package:safelens_mobile/core/motion.dart';
import 'package:safelens_mobile/core/success.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/core/token_storage.dart';
import 'package:safelens_mobile/core/ui.dart';
import 'package:safelens_mobile/features/auth/auth_controller.dart';
import 'package:safelens_mobile/features/auth/onboarding_screen.dart';
import 'package:safelens_mobile/features/auth/user.dart';
import 'package:safelens_mobile/features/detection/scan_effect.dart';
import 'package:safelens_mobile/features/home/home_screen.dart';
import 'package:safelens_mobile/features/incidents/incident.dart';
import 'package:safelens_mobile/features/incidents/incidents_repository.dart';

import 'incidents_test.dart' show incidentJson;

Widget app(Widget home, {bool reduced = false}) => MaterialApp(
      theme: SafeLensTheme.light,
      home: MediaQuery(data: MediaQueryData(size: const Size(800, 600), disableAnimations: reduced), child: home),
    );

void main() {
  test('every background photo is bundled, with its credits', () {
    for (final p in Photos.all) {
      expect(File(p).existsSync(), isTrue, reason: p);
      expect(File(p).lengthSync(), lessThan(300 * 1024), reason: '$p est trop lourde');
    }
    final credits = File('assets/images/CREDITS.txt').readAsStringSync();
    for (final n in ['platform', 'flare', 'rig', 'pumpjack', 'dunes']) {
      expect(credits, contains('$n.jpg'));
    }
  });

  testWidgets('the success card closes by itself, then the caller continues', (t) async {
    var next = false;
    await t.pumpWidget(app(Builder(
      builder: (c) => TextButton(
        onPressed: () async {
          await showSuccess(c, title: 'Rapport envoyé', subtitle: 'INC-1');
          next = true;
        },
        child: const Text('go'),
      ),
    )));
    await t.tap(find.text('go'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 900));
    expect(find.text('Rapport envoyé'), findsOneWidget);
    expect(next, isFalse);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('success')), findsNothing);
    expect(next, isTrue);
  });

  testWidgets('a tap closes the success card once', (t) async {
    await t.pumpWidget(app(Builder(
      builder: (c) => TextButton(onPressed: () => showSuccess(c, title: 'OK', offline: true), child: const Text('go')),
    )));
    await t.tap(find.text('go'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tapAt(const Offset(20, 20));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('success')), findsNothing);
    expect(find.text('go'), findsOneWidget); // l'écran d'origine n'a pas été fermé
  });

  for (final reduced in [false, true]) {
    testWidgets('a card opens into its page and comes back (reduced motion: $reduced)', (t) async {
      String? result;
      await t.pumpWidget(app(
        reduced: reduced,
        Scaffold(
          body: Builder(
            builder: (c) => AppCard(
              onTap: () async => result = await openFrom<String>(
                  c, (p) => Scaffold(body: TextButton(onPressed: () => Navigator.pop(p, 'fait'), child: const Text('retour')))),
              child: const Text('carte'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('carte'));
      await t.pumpAndSettle();
      expect(find.text('retour'), findsOneWidget);
      await t.tap(find.text('retour'));
      await t.pumpAndSettle();
      expect(find.text('carte'), findsOneWidget);
      expect(result, 'fait');
    });
  }

  testWidgets('an AI-filled field is revealed and stays usable', (t) async {
    final c = TextEditingController(text: 'Fuite');
    Widget field(bool on) => app(Scaffold(body: AiReveal(on: on, value: 'Fuite', order: 2, child: TextField(controller: c))));
    await t.pumpWidget(field(false));
    await t.enterText(find.byType(TextField), 'avant');
    await t.pumpWidget(field(true));
    await t.pumpAndSettle();
    expect(find.text('avant'), findsOneWidget); // le champ n'a pas été recréé
    await t.enterText(find.byType(TextField), 'après');
    expect(c.text, 'après');
  });

  testWidgets('onboarding goes through its three photo pages', (t) async {
    var done = false;
    await t.pumpWidget(MaterialApp(theme: SafeLensTheme.light, home: OnboardingScreen(onDone: () => done = true)));
    for (var i = 0; i < 3; i++) {
      await t.pumpAndSettle();
      expect(find.byType(PhotoBackdrop), findsOneWidget);
      await t.tap(find.byKey(const Key('onboarding-next')));
    }
    await t.pumpAndSettle();
    expect(done, isTrue);
  });

  testWidgets('the three counters of the home screen share the full width', (t) async {
    t.view
      ..physicalSize = const Size(412, 892)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final auth = AuthController(_Api())..user = User.fromJson({'id': 'u', 'fullName': 'Sami', 'email': 's@t.tn', 'role': 'inspector', 'siteId': null});
    await t.pumpWidget(MaterialApp(
        theme: SafeLensTheme.light, home: HomeScreen(auth: auth, repository: _Reports(), syncEvery: const Duration(days: 1))));
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    double width(String label) => t.getSize(find.ancestor(of: find.text(label), matching: find.byType(AppCard)).first).width;
    expect(width('Ce mois'), closeTo((412 - 32 - 20) / 3, 1));
    expect(width('Clôturés'), closeTo(width('Ce mois'), 1));
    expect(find.text('Fuite pompe'), findsOneWidget);
    await t.pumpWidget(const SizedBox()); // arrête les minuteries de l'écran
  });
}

class _Api extends ApiClient {
  _Api() : super(tokens: TokenStorage());

  @override
  Future<Map<String, String>> authHeaders() async => {};
}

class _Reports extends IncidentsRepository {
  _Reports() : super(_Api());

  @override
  Future<List<Incident>> mine() async => [Incident.fromJson(incidentJson())];
}
