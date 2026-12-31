import 'dart:convert';
import 'dart:ffi' show DynamicLibrary;
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:safelens_mobile/core/api_client.dart';
import 'package:safelens_mobile/core/i18n.dart';
import 'package:safelens_mobile/core/offline_cache.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/features/auth/auth_controller.dart';
import 'package:safelens_mobile/features/incidents/incident.dart';
import 'package:safelens_mobile/features/incidents/incidents_repository.dart';
import 'package:safelens_mobile/features/incidents/new_incident_screen.dart';
import 'package:safelens_mobile/features/incidents/outbox.dart';
import 'package:safelens_mobile/features/incidents/widgets/voice_recorder.dart';
import 'package:safelens_mobile/features/offline/local_report.dart';
import 'package:safelens_mobile/features/offline/local_voice.dart';
import 'package:safelens_mobile/features/offline/offline_screen.dart';
import 'package:safelens_mobile/features/offline/voice_packs.dart';
import 'package:safelens_mobile/features/offline/wav.dart';
import 'package:safelens_mobile/features/sites/site.dart';

import 'accounts_test.dart' show MemoryStorage;
import 'incidents_test.dart' show incidentJson;

/// WAV 16 bits ; [padding] : bloc que l'iPhone glisse avant le son.
Uint8List wav(List<int> samples, {int rate = 16000, int channels = 1, int padding = 0, int? announced}) {
  final b = BytesBuilder();
  void u32(int v) => b.add((ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
  void u16(int v) => b.add((ByteData(2)..setUint16(0, v & 0xFFFF, Endian.little)).buffer.asUint8List());
  b.add(ascii.encode('RIFF'));
  u32(0);
  b.add(ascii.encode('WAVEfmt '));
  u32(16);
  u16(1);
  u16(channels);
  u32(rate);
  u32(rate * 2 * channels);
  u16(2 * channels);
  u16(16);
  if (padding > 0) {
    b.add(ascii.encode('FLLR'));
    u32(padding);
    b.add(Uint8List(padding));
  }
  b.add(ascii.encode('data'));
  u32(announced ?? samples.length * 2);
  samples.forEach(u16);
  return b.toBytes();
}

ApiClient api() => ApiClient(tokens: MemoryStorage());

/// Pas de réseau, sauf si [up].
class FieldApi extends ApiClient {
  FieldApi() : super(tokens: MemoryStorage()..token = 'jeton');

  bool up = true;
  final sites = [
    {'id': 'eb', 'name': 'Champ d’El Borma', 'kind': 'field', 'lat': 31.7, 'lng': 9.2},
    {'id': 'as', 'name': 'Ashtart', 'kind': 'offshore', 'lat': 34.3, 'lng': 11.4},
  ];

  T _or<T>(T v) {
    online.value = up;
    return up ? v : throw ApiException('Serveur injoignable');
  }

  @override
  Future<Map<String, dynamic>> get(String path) async => _or(path == '/auth/me'
      ? {'id': 'u1', 'fullName': 'Sami', 'email': 's@etap.tn', 'role': 'inspector', 'siteId': null}
      : path == '/offline/voice'
          ? {'packs': [const VoicePack(id: 'fr-en', languages: ['fr', 'en'], size: 132469191).toJson()]}
          : {'items': [incidentJson(status: 'submitted')]});

  @override
  Future<List<dynamic>> getList(String path) async => _or(sites);
}

class Phone extends LocalVoice {
  Phone(this.text) : super(packs: VoicePacks());
  final String? text;

  @override
  bool ready(VoiceLanguage l) => text != null;

  @override
  Future<String?> transcribe(String path, VoiceLanguage l) async => text;
}

void main() {
  late Directory dir;
  setUp(() async {
    AppSettings.instance.reset();
    dir = Directory.systemTemp.createTempSync('offline');
  });
  tearDown(() {
    OfflineCache.instance.close();
    dir.deleteSync(recursive: true);
  });

  group('copies hors ligne', () {
    test('le serveur d’abord, la dernière copie sans réseau, et un refus reste un refus', () async {
      await OfflineCache.instance.open(dir);
      final a = FieldApi();
      final repo = IncidentsRepository(a);
      expect((await repo.mine()).single.status, IncidentStatus.submitted);
      a.up = false;
      expect((await repo.mine()).single.title, incidentJson(status: 'submitted')['title']);
      await expectLater(OfflineCache.instance.through('incidents', () async => throw ApiException('refus', statusCode: 403)), throwsA(isA<ApiException>()));
      await expectLater(OfflineCache.instance.through('jamais-vu', () async => throw ApiException('coupure')), throwsA(isA<ApiException>()));
      await OfflineCache.instance.clear();
      await expectLater(repo.mine(), throwsA(isA<ApiException>()));
    });

    test('sans réseau, les distances sont recalculées depuis la position du moment', () async {
      await OfflineCache.instance.open(dir);
      final a = FieldApi();
      await SitesRepository(a).list();
      a.up = false;
      final near = await SitesRepository(a).list(lat: 34.3, lng: 11.4);
      expect(near.map((s) => s.id), ['as', 'eb']);
      expect(near.first.distanceKm, 0);
      expect(near.last.distanceKm, closeTo(354, 6));
      expect((await SitesRepository(a).list()).map((s) => s.name), ['Ashtart', 'Champ d’El Borma']);
    });

    test('l’application s’ouvre sans réseau avec le profil et les sites de l’inspecteur', () async {
      await OfflineCache.instance.open(dir);
      final a = FieldApi();
      await AuthController(a).restore();
      a.up = false;
      final again = AuthController(a);
      await again.restore();
      expect(again.status, AuthStatus.authenticated);
      expect(again.user?.fullName, 'Sami');
      await again.logout(); // rien ne reste pour la personne suivante
      expect(await OfflineCache.instance.read<Map<String, dynamic>>('me'), isNull);
    });
  });

  test('un rapport ne part jamais au nom de quelqu’un d’autre', () async {
    final outbox = Outbox(IncidentsRepository(api()), baseDir: () async => dir)..owner = 'sami';
    await outbox.add(IncidentDraft(clientUuid: 'a')..title = 'Fuite');
    outbox.owner = 'amira';
    expect(outbox.pending, 0);
    expect(await outbox.flush(), isEmpty);
    final again = Outbox(IncidentsRepository(api()), baseDir: () async => dir)..owner = 'sami';
    await again.load();
    expect(again.pending, 1);
  });

  group('son', () {
    test('lit un WAV d’iPhone, avec son bloc de remplissage, en mono ou en stéréo', () {
      final s = readWav(wav([0, 16384, -32768], rate: 44100, padding: 4044))!;
      expect(s.rate, 44100);
      expect(s.samples, [0, 0.5, -1]);
      expect(readWav(wav([16384, 0, -16384, -16384], channels: 2))!.samples, [0.25, -0.5]);
      expect(readWav(wav([1, 2, 3], announced: 0))!.samples, hasLength(3)); // enregistrement coupé
      expect(readWav(Uint8List(200)), isNull);
      expect(readWav(Uint8List(3)), isNull);
    });

    test('coupe une longue note dans les silences, sans rien perdre', () {
      const rate = 1000;
      final s = Float32List.fromList([for (var i = 0; i < 50 * rate; i++) (i ~/ rate) % 9 == 8 ? 0.0 : sin(i.toDouble())]);
      final parts = splitAtPauses(s, rate);
      expect(parts.fold<int>(0, (n, p) => n + p.length), s.length);
      expect(parts.every((p) => p.length <= 20 * rate), isTrue);
      var at = 0;
      for (final p in parts.take(parts.length - 1)) {
        at += p.length;
        expect((at ~/ rate) % 9, 8, reason: 'coupé à $at');
      }
      expect(splitAtPauses(Float32List(10), rate), hasLength(1));
    });
  });

  group('rapport sans réseau', () {
    test('une lettre reste une lettre : les positions ne bougent pas', () {
      const s = 'Fuite À L’ŒUVRE près du séparateur, الورشة أإآى';
      expect(LocalReport.fold(s).length, s.length);
      expect(LocalReport.fold('Électricité'), 'electricite');
    });

    test('type, gravité et lieu', () {
      for (final (note, type, severity, place) in [
        ('au parc à tubes deux agents travaillent sans casque pendant le levage', IncidentType.ppe, Severity.high, 'parc à tubes deux agents travaillent'),
        ('Petite fuite d’huile sous la pompe P-102, pas de blessé', IncidentType.leak, Severity.medium, 'pompe P-102'),
        ('Alarme H2S au puits EB-7', IncidentType.leak, Severity.critical, 'puits EB-7'),
        ('Un opérateur a glissé dans l’escalier, entorse à la cheville', IncidentType.fall, Severity.medium, 'escalier'),
        ('Fumée sans flamme dans le hangar', IncidentType.smoke, Severity.high, 'hangar'),
        ('L’armoire électrique fuit de l’eau dans l’atelier', IncidentType.electrical, Severity.high, 'armoire électrique fuit de l’eau dans l’atelier'),
        ('deux ouvriers travaillentans casque sur le quai', IncidentType.ppe, Severity.medium, 'quai'),
        ('Extincteur périmé dans le bureau', IncidentType.other, Severity.low, 'bureau'),
        ('Thick smoke coming from the compressor house', IncidentType.smoke, Severity.high, 'compressor house'),
        ('عامل بدون خوذة قرب المضخة', IncidentType.ppe, Severity.medium, 'المضخة'),
      ]) {
        expect(LocalReport.classify(note), (type, severity), reason: note);
        expect(LocalReport.place(note), place, reason: note);
      }
      expect(LocalReport.place('Une élingue a lâché, personne n’est blessé'), isEmpty);
    });

    test('ce que la note ne dit pas est demandé ; la photo aide', () {
      final a = LocalReport.build(note: 'il faut venir voir', seen: {'no_helmet'}, photos: 'Constaté : sans casque (1).');
      expect(a.type, IncidentType.ppe);
      expect(a.missingFields, ['place']);
      expect(a.description, 'Il faut venir voir\nConstaté : sans casque (1).');
      final b = LocalReport.build(note: 'le manomètre est cassé depuis hier matin et personne ne l’a changé', seen: {}, photos: '');
      expect(b.missingFields, ['type', 'place']);
      expect(b.title, 'Le manomètre est cassé depuis hier matin et…');
    });

    test('retrouve le site, même mal entendu, et ne devine pas', () {
      Site s(String id, String name) => Site(id: id, name: name, kind: SiteKind.field);
      final sites = [s('eb', 'Champ d’El Borma'), s('as', 'Ashtart'), s('sk', 'Terminal de La Skhira'), s('na', 'Nawara')];
      expect(LocalReport.siteIn('fuite de gaz à el borna près du bac', sites)?.id, 'eb');
      expect(LocalReport.siteIn('sur la plateforme achtart', sites)?.id, 'as');
      expect(LocalReport.siteIn('au terminal de la skhira', sites)?.id, 'sk');
      expect(LocalReport.siteIn('fuite au terminal', sites), isNull);
      expect(LocalReport.siteIn('', sites), isNull);
    });

    test('80 notes annotées du projet', () {
      final f = File(Platform.environment['NOTES'] ?? '');
      if (!f.existsSync()) return markTestSkipped('NOTES non fourni');
      final cases = (jsonDecode(f.readAsStringSync()) as List).cast<Map<String, dynamic>>();
      var type = 0, severity = 0, withSeverity = 0;
      for (final c in cases) {
        final (t, s) = LocalReport.classify(c['note'] as String);
        if (t.api == c['type']) type++;
        if (c['severity'] != null) {
          withSeverity++;
          if (s.api == c['severity']) severity++;
        }
      }
      // ignore: avoid_print
      print('NOTES ${cases.length} type ${(100 * type / cases.length).round()} % gravité ${withSeverity == 0 ? '-' : (100 * severity / withSeverity).round()} %');
    });
  });

  test('sans réseau, reconnaît un danger qui s’étend, pas encore maîtrisé', () {
    bool must(String note) {
      final (t, s) = LocalReport.classify(note);
      return LocalReport.mustEvacuate(note, t, s);
    }

    for (final n in ['incendie au bac 3, grosses flammes', 'fuite de gaz sur la vanne V-12, le détecteur a sonné', 'le feu n’est pas éteint', 'fire near the pump']) {
      expect(must(n), isTrue, reason: n);
    }
    for (final n in ['un ouvrier sans casque', 'le feu est éteint', 'exercice incendie ce matin', 'petite fuite d’huile sur la pompe']) {
      expect(must(n), isFalse, reason: n);
    }
  });

  group('modèles de parole', () {
    late HttpServer server;
    late ApiClient client;
    late VoicePack pack;
    final data = Uint8List.fromList(List.generate(1500000, (i) => i * 7 % 251));
    final ranges = <String?>[];

    setUp(() async {
      HttpOverrides.global = null; // vrai serveur local, au lieu des réponses 400 des tests d'écrans
      ranges.clear();
      server = await HttpServer.bind('127.0.0.1', 0);
      server.listen((r) async {
        final range = r.headers.value('range');
        ranges.add(range);
        final from = range == null ? 0 : int.parse(range.substring(6, range.length - 1));
        r.response.statusCode = range == null ? 200 : 206;
        r.response.contentLength = data.length - from;
        r.response.add(data.sublist(from));
        await r.response.close();
      });
      client = api()..dio.options.baseUrl = 'http://127.0.0.1:${server.port}';
      pack = VoicePack(id: 'fr-en', languages: const ['fr', 'en'], size: data.length, files: [(name: 'model.int8.onnx', size: data.length, sha256: '${sha256.convert(data)}')]);
    });
    tearDown(() => server.close(force: true));

    test('télécharge, vérifie, garde après un redémarrage, puis supprime', () async {
      final packs = VoicePacks(baseDir: () async => dir);
      await packs.open();
      expect(packs.has(VoiceLanguage.fr), isFalse);
      await packs.download(client, pack);
      expect(packs.has(VoiceLanguage.fr) && packs.has(VoiceLanguage.en), isTrue);
      expect(packs.has(VoiceLanguage.ar), isFalse);
      final again = VoicePacks(baseDir: () async => dir);
      await again.open();
      expect(File('${again.folderFor(VoiceLanguage.fr)}/model.int8.onnx').readAsBytesSync(), data);
      await again.remove(pack);
      expect(again.has(VoiceLanguage.fr), isFalse);
    });

    test('reprend un téléchargement coupé', () async {
      final packs = VoicePacks(baseDir: () async => dir);
      await packs.open();
      final part = File('${dir.path}/voice/fr-en/model.int8.onnx.part')..createSync(recursive: true);
      part.writeAsBytesSync(data.sublist(0, 1000000));
      await packs.download(client, pack);
      expect(ranges, ['bytes=1000000-']);
      expect(packs.has(VoiceLanguage.fr), isTrue);
    });

    test('refuse un fichier abîmé', () async {
      final packs = VoicePacks(baseDir: () async => dir);
      await packs.open();
      final bad = VoicePack(id: 'fr-en', languages: const ['fr'], size: data.length, files: [(name: 'model.int8.onnx', size: data.length, sha256: 'f' * 64)]);
      await expectLater(packs.download(client, bad), throwsA(isA<ApiException>()));
      expect(packs.has(VoiceLanguage.fr), isFalse);
      expect(packs.busy, isFalse);
      expect(Directory('${dir.path}/voice/fr-en').listSync(), isEmpty);
    });
  });

  // Vrai modèle, sur l'ordinateur : VOICE_MODELS (dossier fr-en, ar), VOICE_LIB (bibliothèque), VOICE_NOTE (fichier .wav).
  test('vraie transcription, sans réseau', () async {
    final env = Platform.environment;
    if (env['VOICE_MODELS'] == null) return markTestSkipped('VOICE_MODELS non fourni');
    // Windows a déjà une vieille bibliothèque du même nom : on charge d'abord celle du paquet.
    if (Platform.isWindows) DynamicLibrary.open('${env['VOICE_LIB']}\\onnxruntime.dll');
    final root = Directory('${dir.path}/voice')..createSync();
    final packs = [
      for (final (id, langs) in [('fr-en', ['fr', 'en']), ('ar', ['ar'])])
        {'id': id, 'languages': langs, 'size': 1, 'files': [for (final n in ['model.int8.onnx', 'tokens.txt']) {'name': n, 'size': 1, 'sha256': ''}]},
    ];
    for (final id in ['fr-en', 'ar']) {
      Directory('${root.path}/$id').createSync();
      for (final n in ['model.int8.onnx', 'tokens.txt']) {
        File('${env['VOICE_MODELS']}/$id/$n').copySync('${root.path}/$id/$n');
      }
    }
    File('${root.path}/packs.json').writeAsStringSync(jsonEncode(packs));
    final p = VoicePacks(baseDir: () async => dir);
    await p.open();
    final voice = LocalVoice(packs: p, library: env['VOICE_LIB']);
    for (final f in env['VOICE_NOTE']!.split(';')) {
      final lang = VoiceLanguageX.parse(f.split('|').first), path = f.split('|').last;
      final t = Stopwatch()..start();
      final text = await voice.transcribe(path, lang);
      // ignore: avoid_print
      print('VOIX ${lang.api} ${t.elapsedMilliseconds} ms : $text');
      expect(text, isNotEmpty);
      final r = LocalReport.build(note: text!, seen: {}, photos: '');
      // ignore: avoid_print
      print('  → ${r.title} | ${r.type?.api} | ${r.suggestedSeverity?.api} | ${r.place}');
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  group('écrans', () {
    Future<void> open(WidgetTester t, Widget w) async {
      t.view
        ..physicalSize = const Size(412, 1600)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(theme: SafeLensTheme.light, home: w));
      await t.pump(const Duration(milliseconds: 600));
    }

    testWidgets('sans réseau, la note remplit le rapport, puis il reste sur le téléphone', (t) async {
      final a = FieldApi()..up = false;
      a.online.value = false;
      final outbox = _MemoryOutbox(IncidentsRepository(a));
      await open(
        t,
        Builder(
          builder: (c) => TextButton(
            onPressed: () => Navigator.push(
                c,
                MaterialPageRoute<void>(
                    builder: (_) => NewIncidentScreen(
                        repository: IncidentsRepository(a),
                        outbox: outbox,
                        locate: false,
                        detector: () async => null,
                        picker: _NoPicker(),
                        voice: Phone('fuite de gaz sur la vanne V-12, le détecteur a sonné')))),
            child: const Text('go'),
          ),
        ),
      );
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      t.widget<VoiceRecorder>(find.byType(VoiceRecorder)).onChanged('note.wav');
      await t.pumpAndSettle();
      expect(t.widget<VoiceRecorder>(find.byType(VoiceRecorder)).uncompressed, isTrue);
      expect(find.text('Fuite : vanne V-12'), findsOneWidget);
      expect(find.byKey(const Key('danger-offline')), findsOneWidget); // du gaz : personne n'est prévenu
      expect(find.text('Vérifiez les champs avant d’envoyer.'), findsOneWidget);
      await t.tap(find.byKey(const Key('send')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 900));
      expect(find.text('Enregistré sur le téléphone'), findsOneWidget);
      await t.pumpAndSettle();
      final d = outbox.kept.single;
      expect((d.type, d.severity, d.place), (IncidentType.leak, Severity.high, 'vanne V-12'));
      expect(find.text('go'), findsOneWidget);
    });

    testWidgets('sans la langue sur le téléphone, on dit quoi faire', (t) async {
      final a = FieldApi()..up = false;
      a.online.value = false;
      await open(t, NewIncidentScreen(repository: IncidentsRepository(a), locate: false, detector: () async => null, picker: _NoPicker(), voice: Phone(null)));
      t.widget<VoiceRecorder>(find.byType(VoiceRecorder)).onChanged('note.m4a');
      await t.pumpAndSettle();
      expect(find.textContaining('Profil → Mode hors ligne'), findsOneWidget);
    });

    testWidgets('écran « Mode hors ligne »', (t) async {
      await open(t, OfflineScreen(api: FieldApi(), packs: VoicePacks(baseDir: () async => dir)));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('pack-fr-en')), findsOneWidget);
      expect(find.text('132 Mo'), findsOneWidget);
      expect(find.text('Télécharger'), findsOneWidget);
    });
  });
}

class _NoPicker extends ImagePicker {}

class _MemoryOutbox extends Outbox {
  _MemoryOutbox(super.repository);
  final kept = <IncidentDraft>[];

  @override
  Future<void> add(IncidentDraft d, {List<String> aiFields = const []}) async => kept.add(d);
}
