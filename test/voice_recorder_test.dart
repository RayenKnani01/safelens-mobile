import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record/record.dart';
import 'package:safelens_mobile/core/i18n.dart';
import 'package:safelens_mobile/features/incidents/widgets/voice_recorder.dart';

/// Micro simulé : [aac] et [wav] sont les tailles des fichiers obtenus avec chaque format.
class FakeRecorder implements AudioRecorder {
  FakeRecorder({required this.aac, required this.wav, this.refuse = false});

  final int aac;
  final int wav;
  final bool refuse;
  final configs = <RecordConfig>[];
  String? _path;

  @override
  Future<bool> hasPermission({bool request = true}) async => true;

  @override
  Future<void> start(RecordConfig config, {required String path}) async {
    configs.add(config);
    if (refuse && config.encoder == AudioEncoder.aacLc) throw Exception('format refusé');
    _path = path;
  }

  @override
  Stream<Amplitude> onAmplitudeChanged(Duration interval) => const Stream.empty();

  @override
  Future<String?> stop() async {
    File(_path!).writeAsBytesSync(List.filled(configs.last.encoder == AudioEncoder.wav ? wav : aac, 0));
    return _path;
  }

  @override
  Future<void> dispose() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory dir;
  setUp(() {
    AppSettings.instance.reset();
    dir = Directory.systemTemp.createTempSync('note');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> show(WidgetTester t, FakeRecorder mic, List<String?> notes) => t.pumpWidget(
        MaterialApp(home: Scaffold(body: VoiceRecorder(onChanged: notes.add, recorder: mic, folder: dir))),
      );

  // runAsync : l'arrêt du flux de niveaux se termine hors de l'horloge simulée.
  Future<void> tap(WidgetTester t) async {
    await t.tap(find.byKey(const Key('record')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  }

  Future<void> record(WidgetTester t) async {
    await tap(t);
    if (find.textContaining('Enregistrement…').evaluate().isNotEmpty) await tap(t);
  }

  test('iPhone : un débit que l’encodeur d’Apple accepte ; Android ne change pas', () {
    final ios = VoiceRecorder.config(ios: true, wav: false);
    expect((ios.encoder, ios.sampleRate, ios.bitRate, ios.numChannels), (AudioEncoder.aacLc, 44100, 64000, 1));
    final android = VoiceRecorder.config(ios: false, wav: false);
    expect((android.encoder, android.sampleRate, android.numChannels), (AudioEncoder.aacLc, 16000, 1));
  });

  testWidgets('une note normale est transmise', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final mic = FakeRecorder(aac: 5000, wav: 5000);
    final notes = <String?>[];
    await show(t, mic, notes);
    await record(t);
    debugDefaultTargetPlatformOverride = null;
    expect(mic.configs.single.sampleRate, 44100);
    expect(notes.single, endsWith('.m4a'));
    expect(find.textContaining('Note vocale'), findsOneWidget);
  });

  testWidgets('fichier vide : rien n’est envoyé, on le dit, et l’essai suivant se passe de l’encodeur', (t) async {
    final mic = FakeRecorder(aac: 28, wav: 5000);
    final notes = <String?>[];
    await show(t, mic, notes);
    await record(t);
    expect(notes, isEmpty);
    expect(find.text('Aucun son enregistré. Réessayez.'), findsOneWidget);
    await record(t);
    expect(mic.configs.last.encoder, AudioEncoder.wav);
    expect(notes.single, endsWith('.wav'));
    expect(find.text('Aucun son enregistré. Réessayez.'), findsNothing);
  });

  testWidgets('format refusé par le téléphone : un message, puis l’essai suivant marche', (t) async {
    final mic = FakeRecorder(aac: 5000, wav: 5000, refuse: true);
    final notes = <String?>[];
    await show(t, mic, notes);
    await record(t);
    expect(notes, isEmpty);
    expect(find.text('L’enregistrement n’a pas démarré. Réessayez.'), findsOneWidget);
    await record(t);
    expect(notes.single, endsWith('.wav'));
  });
}
