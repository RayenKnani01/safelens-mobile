import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/api_client.dart';
import '../../core/i18n.dart';
import '../incidents/incidents_repository.dart' show VoiceLanguage, VoiceLanguageX;

/// Modèle de parole gardé sur le téléphone : il transforme une note vocale en texte sans réseau.
class VoicePack {
  const VoicePack({required this.id, required this.languages, required this.size, this.files = const []});

  factory VoicePack.fromJson(Map<String, dynamic> j) => VoicePack(
        id: j['id'] as String,
        languages: (j['languages'] as List).cast<String>(),
        size: (j['size'] as num).toInt(),
        files: [
          for (final f in (j['files'] as List? ?? const []).cast<Map<String, dynamic>>())
            (name: f['name'] as String, size: (f['size'] as num).toInt(), sha256: f['sha256'] as String),
        ],
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'languages': languages,
        'size': size,
        'files': [for (final f in files) {'name': f.name, 'size': f.size, 'sha256': f.sha256}],
      };

  final String id;
  final List<String> languages;
  final int size;
  final List<({String name, int size, String sha256})> files;

  String get label => languages.map((l) => VoiceLanguageX.parse(l).label).join(' · ');
  String get sizeLabel => tr('{0} Mo', [(size / 1e6).round()]);
}

/// Modèles de parole : ceux du téléphone et ceux que le serveur propose.
/// Le téléchargement reprend où il s'était arrêté, et chaque fichier est vérifié avant d'être utilisé.
class VoicePacks extends ChangeNotifier {
  VoicePacks({Future<Directory> Function()? baseDir}) : _baseDir = baseDir ?? getApplicationSupportDirectory;

  static VoicePacks instance = VoicePacks();

  final Future<Directory> Function() _baseDir;
  String? _root;
  final Map<String, VoicePack> _installed = {};
  List<VoicePack> _offered = const [];

  /// Téléchargement en cours : id du modèle, octets reçus.
  String? _loadingId;
  int _received = 0;
  CancelToken? _cancel;

  /// Ce que montre l'écran : modèles du téléphone, puis ceux du serveur.
  List<VoicePack> get all => [..._installed.values, ..._offered.where((p) => !_installed.containsKey(p.id))];
  bool isInstalled(String id) => _installed.containsKey(id);
  bool isLoading(String id) => _loadingId == id;
  bool get busy => _loadingId != null;
  double progress(VoicePack p) => p.size == 0 ? 0 : (_received / p.size).clamp(0, 1);

  /// Dossier du modèle qui comprend cette langue, ou null.
  String? folderFor(VoiceLanguage l) {
    final p = _installed.values.where((p) => p.languages.contains(l.api)).firstOrNull;
    return p == null ? null : _path(p.id);
  }

  bool has(VoiceLanguage l) => folderFor(l) != null;

  String _path(String id, [String? file]) => [_root!, id, if (file != null) file].join(Platform.pathSeparator);
  File get _index => File('$_root${Platform.pathSeparator}packs.json');

  /// Au démarrage : modèles déjà sur le téléphone.
  Future<void> open() async {
    try {
      _root = '${(await _baseDir()).path}${Platform.pathSeparator}voice';
      await Directory(_root!).create(recursive: true);
      if (await _index.exists()) {
        for (final j in jsonDecode(await _index.readAsString()) as List) {
          final p = VoicePack.fromJson(j as Map<String, dynamic>);
          if (p.files.every((f) => File(_path(p.id, f.name)).existsSync())) _installed[p.id] = p;
        }
      }
    } catch (e) {
      debugPrint('Modèles de parole illisibles : $e');
    }
    notifyListeners();
  }

  /// Modèles que le serveur propose. Lève une erreur sans réseau.
  Future<void> refresh(ApiClient api) async {
    final r = await api.get('/offline/voice');
    _offered = [for (final j in (r['packs'] as List? ?? const [])) VoicePack.fromJson(j as Map<String, dynamic>)];
    notifyListeners();
  }

  Future<void> download(ApiClient api, VoicePack p) async {
    if (busy || _root == null) return;
    _loadingId = p.id;
    _received = 0;
    final cancel = _cancel = CancelToken();
    notifyListeners();
    try {
      await Directory(_path(p.id)).create(recursive: true);
      for (final f in p.files) {
        await _fetch(api, p.id, f, cancel);
      }
      _installed[p.id] = p;
      await _save();
    } on DioException catch (e) {
      if (!CancelToken.isCancel(e)) throw ApiException(tr('Téléchargement interrompu. Touchez à nouveau pour le reprendre.'));
    } finally {
      _loadingId = null;
      _cancel = null;
      notifyListeners();
    }
  }

  void cancel() => _cancel?.cancel();

  Future<void> _fetch(ApiClient api, String id, ({String name, int size, String sha256}) f, CancelToken cancel) async {
    final done = File(_path(id, f.name)), part = File('${done.path}.part');
    final before = _received;
    if (await done.exists() && await done.length() == f.size) {
      _received += f.size;
      return;
    }
    var have = await part.exists() ? await part.length() : 0;
    if (have > f.size) {
      await part.delete();
      have = 0;
    }
    if (have < f.size) {
      final res = await api.dio.get<ResponseBody>(
        '/offline/voice/$id/${f.name}',
        cancelToken: cancel,
        options: Options(responseType: ResponseType.stream, receiveTimeout: const Duration(seconds: 60), headers: {if (have > 0) 'Range': 'bytes=$have-'}),
      );
      if (res.statusCode != 206) have = 0; // le serveur a renvoyé le fichier entier
      final out = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
      _received = before + have;
      var shown = _received;
      try {
        await for (final chunk in res.data!.stream) {
          out.add(chunk);
          _received += chunk.length;
          if (_received - shown > 700000) {
            shown = _received;
            await out.flush(); // le disque suit le réseau : la mémoire ne grossit pas
            notifyListeners();
          }
        }
      } finally {
        await out.close();
      }
    }
    _received = before + f.size;
    notifyListeners();
    if (await part.length() != f.size || await sha256Of(part.path) != f.sha256) {
      await part.delete();
      throw ApiException(tr('Le fichier reçu est abîmé. Recommencez le téléchargement.'));
    }
    await part.rename(done.path);
  }

  Future<void> remove(VoicePack p) async {
    _installed.remove(p.id);
    await _save();
    notifyListeners();
    try {
      await Directory(_path(p.id)).delete(recursive: true);
    } catch (_) {}
  }

  Future<void> _save() => _index.writeAsString(jsonEncode([for (final p in _installed.values) p.toJson()]), flush: true);
}

/// Empreinte d'un gros fichier, calculée hors du fil de l'écran.
Future<String> sha256Of(String path) => Isolate.run(() async => (await sha256.bind(File(path).openRead()).first).toString());
