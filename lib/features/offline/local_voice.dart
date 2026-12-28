import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../incidents/incidents_repository.dart' show VoiceLanguage;
import 'voice_packs.dart';
import 'wav.dart';

/// Note vocale → texte, sur le téléphone, sans réseau.
class LocalVoice {
  LocalVoice({VoicePacks? packs, this.library}) : _packs = packs;

  static LocalVoice instance = LocalVoice();

  final VoicePacks? _packs;
  VoicePacks get packs => _packs ?? VoicePacks.instance;

  /// Dossier de la bibliothèque native (tests sur ordinateur) ; sur le téléphone, elle est dans l'application.
  final String? library;

  bool ready(VoiceLanguage l) => packs.has(l);

  /// Texte de la note, ou null si ce téléphone ne peut pas la lire (langue pas téléchargée, format compressé, panne).
  Future<String?> transcribe(String path, VoiceLanguage l) async {
    final folder = packs.folderFor(l);
    if (folder == null) return null;
    final lib = library;
    try {
      return await Isolate.run(() => _read(path, folder, lib));
    } catch (e) {
      debugPrint('Note vocale sans réseau : $e');
      return null;
    }
  }

  /// Le modèle n'est chargé que le temps de la note : il occupe plusieurs centaines de Mo.
  static String? _read(String path, String folder, String? lib) {
    final wav = readWav(File(path).readAsBytesSync());
    if (wav == null) return null;
    sherpa.initBindings(lib);
    final sep = Platform.pathSeparator;
    final recognizer = sherpa.OfflineRecognizer(sherpa.OfflineRecognizerConfig(
      model: sherpa.OfflineModelConfig(
        nemoCtc: sherpa.OfflineNemoEncDecCtcModelConfig(model: '$folder${sep}model.int8.onnx'),
        tokens: '$folder${sep}tokens.txt',
        numThreads: 2,
        debug: false,
      ),
    ));
    try {
      final text = <String>[];
      for (final piece in splitAtPauses(wav.samples, wav.rate)) {
        final stream = recognizer.createStream();
        try {
          stream.acceptWaveform(samples: piece, sampleRate: wav.rate);
          recognizer.decode(stream);
          text.add(recognizer.getResult(stream).text.trim());
        } finally {
          stream.free();
        }
      }
      return text.where((t) => t.isNotEmpty).join(' ').trim();
    } finally {
      recognizer.free();
    }
  }
}
