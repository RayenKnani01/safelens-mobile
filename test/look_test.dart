import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/core/adaptive.dart';
import 'package:safelens_mobile/core/api_client.dart';
import 'package:safelens_mobile/core/i18n.dart';
import 'package:safelens_mobile/core/icons.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/core/ui.dart';
import 'package:safelens_mobile/core/token_storage.dart';
import 'package:safelens_mobile/features/auth/auth_controller.dart';
import 'package:safelens_mobile/features/auth/user.dart';
import 'package:safelens_mobile/features/home/home_screen.dart';
import 'package:safelens_mobile/features/incidents/incident.dart';
import 'package:safelens_mobile/features/incidents/incidents_repository.dart';
import 'package:safelens_mobile/features/notifications/app_notification.dart';
import 'package:safelens_mobile/features/notifications/phone_alerts.dart';
import 'package:safelens_mobile/main.dart';

import 'incidents_test.dart' show incidentJson;

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
}

class PhoneApi extends ApiClient {
  PhoneApi() : super(tokens: TokenStorage());

  bool on = false;
  final posts = <(String, Object?)>[];

  @override
  Future<Map<String, String>> authHeaders() async => {};

  @override
  Future<Map<String, dynamic>> get(String path, {Map<String, dynamic>? query}) async => _state;

  Map<String, dynamic> get _state => {'available': true, 'enabled': on, 'topic': on ? 'safelens-abc' : null, 'server': 'https://ntfy.sh'};

  @override
  Future<Map<String, dynamic>> post(String path, Object? body) async {
    posts.add((path, body));
    if (path.endsWith('/test')) return {'sent': true};
    on = (body as Map)['enabled'] == true;
    return _state;
  }
}

class Reports extends IncidentsRepository {
  Reports() : super(PhoneApi());

  @override
  Future<List<Incident>> mine() async => [Incident.fromJson(incidentJson(status: 'submitted'))];
}

AuthController signedIn() => AuthController(PhoneApi())
  ..user = User.fromJson({'id': 'u', 'fullName': 'Sami Ben Ali', 'email': 'sami@etap.com.tn', 'role': 'inspector', 'siteId': null});

AppNotification note(String id, {bool read = false}) =>
    AppNotification.fromJson({'id': id, 'kind': 'incident_critical', 'title': 't', 'body': '', 'read': read, 'createdAt': '2026-12-27T10:00:00.000Z'});


/// L'ancien nom ne doit plus apparaître à l'écran ; il reste dans les noms techniques (classes, stockage, serveur).
final _oldName = RegExp(r"(?<![A-Za-z_])(SafeLens|SAFELENS)(?![A-Za-z_])");

void main() {
  test('le nom affiché est DerrickSafe partout, téléphone compris', () {
    final sources = [
      ...Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')),
      ...Directory('ios/Runner').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.plist') || f.path.endsWith('.strings') || f.path.endsWith('.swift')),
      File('android/app/src/main/AndroidManifest.xml'),
    ];
    for (final f in sources) {
      expect(_oldName.hasMatch(f.readAsStringSync()), isFalse, reason: f.path);
    }
    expect(File('android/app/src/main/AndroidManifest.xml').readAsStringSync(), contains('android:label="DerrickSafe"'));
    expect(File('ios/Runner/Info.plist').readAsStringSync(), contains('<string>DerrickSafe</string>'));
  });

  tearDown(() {
    AppSettings.instance.reset();
    SafeLensColors.dark = false;
    debugDefaultTargetPlatformOverride = null;
  });

  test('l’application ne parle jamais d’IA, dans aucune langue', () {
    final ai = RegExp(r"\bIA\b|\bAI\b|الذكاء الاصطناعي|intelligence artificielle", caseSensitive: true);
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      for (final (n, line) in f.readAsLinesSync().indexed) {
        final code = line.replaceFirst(RegExp(r'(^|\s)//.*$'), '');
        if (code.contains('RegExp(')) continue; // filtre des messages techniques du serveur
        for (final m in RegExp(r"'((?:[^'\\]|\\.)*)'").allMatches(code)) {
          expect(ai.hasMatch(m[1]!), isFalse, reason: '${f.path}:${n + 1} : ${m[1]}');
        }
        expect(code.contains('Icons.auto_awesome'), isFalse, reason: '${f.path}:${n + 1}');
      }
    }
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    for (final dark in [false, true]) {
      test('textes lisibles : ${platform.name}, ${dark ? 'sombre' : 'clair'}', () {
        debugDefaultTargetPlatformOverride = platform;
        SafeLensColors.dark = dark;
        final c = SafeLensColors.card, b = SafeLensColors.background;
        for (final (name, fg, bg) in [
          ('texte sur carte', SafeLensColors.ink, c),
          ('texte sur fond', SafeLensColors.ink, b),
          ('texte discret sur carte', SafeLensColors.muted, c),
          ('texte discret sur fond', SafeLensColors.muted, b),
          ('texte dans un champ', SafeLensColors.ink, SafeLensColors.raised),
          if (platform == TargetPlatform.iOS)
            for (final on in [c, b]) ...[
              ('champ', SafeLensColors.ink, Color.alphaBlend(SafeLensColors.field, on)),
              ('titre du champ', SafeLensColors.muted, Color.alphaBlend(SafeLensColors.field, on)),
            ],
          ('texte ambre', SafeLensColors.onAmber, SafeLensColors.softAmber),
          ('petrol', SafeLensColors.petrol, c),
          for (final s in Severity.values) ('gravité ${s.name}', SafeLensColors.readable(s.color, on: s.softColor), s.softColor),
          for (final s in [SafeLensColors.orange, SafeLensColors.teal, SafeLensColors.red, SafeLensColors.sky, SafeLensColors.amber]) ('lisible', SafeLensColors.readable(s), c),
        ]) {
          expect(contrast(fg, bg), greaterThanOrEqualTo(4.5), reason: name);
        }
        expect(contrast(Colors.white, SafeLensColors.action), greaterThanOrEqualTo(4.5));
        if (platform == TargetPlatform.iOS) expect(contrast(SafeLensColors.accent, c), greaterThanOrEqualTo(4.5));
        debugDefaultTargetPlatformOverride = null;
      });
    }
  }

  testWidgets('clair, sombre ou automatique, sans quitter l’écran', (t) async {
    final auth = signedIn();
    await t.pumpWidget(SafeLensApp(auth: auth, repository: Reports()));
    await t.pump(const Duration(seconds: 1));
    Color ground() => Theme.of(t.element(find.byType(Scaffold).first)).scaffoldBackgroundColor;
    final light = ground();
    t.binding.platformDispatcher.platformBrightnessTestValue = Brightness.dark; // le téléphone passe en sombre
    addTearDown(t.binding.platformDispatcher.clearPlatformBrightnessTestValue);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(SafeLensColors.dark, isTrue);
    expect(ground(), isNot(light));
    AppSettings.instance.setLook(AppLook.light).ignore();
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(ground(), light);
  });

  testWidgets('iPhone : grand titre, barre d’onglets et « + », icônes d’Apple', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    t.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: SafeLensTheme.light, home: HomeScreen(auth: signedIn(), repository: Reports(), syncEvery: const Duration(days: 1))));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(LargeTitle), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.byKey(const Key('new-report')), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.house_fill), findsOneWidget);
    for (final k in ['tile-inspections', 'tile-permits', 'tile-ppe', 'tile-handover']) {
      expect(find.byKey(Key(k)), findsOneWidget);
    }
    await t.tap(find.text('Profil'));
    await t.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('look-picker')), findsOneWidget);
    expect(find.byKey(const Key('phone-alerts-row')), findsOneWidget);
    expect(find.byKey(const Key('gloves-mode')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('iPhone : feuille d’actions, question et roue de choix', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    Object? got;
    int picked = 1;
    await t.pumpWidget(MaterialApp(
      theme: SafeLensTheme.light,
      home: Scaffold(
        body: Builder(
          builder: (c) => StatefulBuilder(
            builder: (c, set) => Column(children: [
              TextButton(onPressed: () async => got = await chooseAction<String>(c, [(value: 'cam', label: 'Prendre une photo', icon: Icons.photo_camera_rounded)]), child: const Text('A')),
              TextButton(onPressed: () async => got = await confirmDialog(c, title: 'Sûr ?', text: '', action: 'Supprimer', danger: true), child: const Text('B')),
              AppSelect<int>(label: 'Type', value: picked, options: const [(value: 1, label: 'Un', icon: null), (value: 2, label: 'Deux', icon: null)], onChanged: (v) => set(() => picked = v)),
            ]),
          ),
        ),
      ),
    ));
    await t.tap(find.text('A'));
    await t.pumpAndSettle();
    expect(find.byType(GlassMenu<String>), findsOneWidget);
    await t.tap(find.text('Prendre une photo'));
    await t.pumpAndSettle();
    expect(got, 'cam');
    await t.tap(find.text('B'));
    await t.pumpAndSettle();
    expect(find.byType(GlassAlert), findsOneWidget);
    await t.tap(find.byKey(const Key('confirm')));
    await t.pumpAndSettle();
    expect(got, isTrue);
    await t.tap(find.text('Un'));
    await t.pumpAndSettle();
    await t.drag(find.byType(CupertinoPicker), const Offset(0, -38));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('picker-ok')));
    await t.pumpAndSettle();
    expect(picked, 2);
    debugDefaultTargetPlatformOverride = null;
  });

  test('chaque icône d’Apple vient de la bonne police', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(AppIcon.native(Icons.home_rounded)!.fontFamily, 'CupertinoIcons');
    expect(AppIcon.native(Icons.oil_barrel_rounded), Icons.oil_barrel_rounded); // pas d'équivalent : icône d'origine
    debugDefaultTargetPlatformOverride = null;
    expect(AppIcon.native(Icons.home_rounded), Icons.home_rounded);
  });

  test('alertes : seulement les nouveautés non lues, jamais la première liste', () {
    final w = AlertWatcher();
    expect(w.fresh([note('1'), note('2')]), isEmpty);
    expect(w.fresh([note('3'), note('1'), note('2')]).map((n) => n.id), ['3']);
    expect(w.fresh([note('3'), note('1')]), isEmpty);
    expect(w.fresh([note('4', read: true), note('3')]), isEmpty);
  });

  testWidgets('alertes sur le téléphone : activer, copier le canal, essayer, couper', (t) async {
    t.view
      ..physicalSize = const Size(412, 1400)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'Clipboard.setData') copied = (c.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final api = PhoneApi();
    await t.pumpWidget(MaterialApp(theme: SafeLensTheme.light, home: PhoneAlertsScreen(api: api)));
    await t.pumpAndSettle();
    expect(find.text('safelens-abc'), findsNothing);
    await t.tap(find.byKey(const Key('phone-alerts')));
    await t.pumpAndSettle();
    expect(api.posts.last.$1, '/notifications/phone');
    expect(find.text('safelens-abc'), findsOneWidget);
    await t.tap(find.text('Copier'));
    await t.pumpAndSettle();
    expect(copied, 'safelens-abc');
    await t.tap(find.byKey(const Key('test-alert')));
    await t.pumpAndSettle();
    expect(find.text('Alerte envoyée : elle arrive dans ntfy.'), findsOneWidget);
    await t.tap(find.byKey(const Key('phone-alerts')));
    await t.pumpAndSettle();
    expect(find.text('safelens-abc'), findsNothing);
  });
}
