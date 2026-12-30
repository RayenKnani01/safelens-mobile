import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'api_client.dart';

/// Dernières réponses utiles du serveur (profil, sites, rapports…), relues quand il n'y a pas de réseau.
/// Elles restent dans le dossier privé de l'application et disparaissent à la déconnexion.
class OfflineCache {
  OfflineCache._();
  static final instance = OfflineCache._();

  Directory? _dir;

  /// Au démarrage. Sans cet appel (tests), rien n'est gardé.
  Future<void> open([Directory? base]) async {
    try {
      final d = Directory('${(base ?? await getApplicationSupportDirectory()).path}${Platform.pathSeparator}cache');
      await d.create(recursive: true);
      _dir = d;
    } catch (e) {
      debugPrint('Données hors ligne indisponibles : $e');
    }
  }

  @visibleForTesting
  void close() => _dir = null;

  File? _file(String key) => _dir == null ? null : File('${_dir!.path}${Platform.pathSeparator}$key.json');

  /// Réponse du serveur, ou la dernière connue si le serveur ne répond pas. Un refus du serveur reste une erreur.
  Future<T> through<T>(String key, Future<T> Function() load) async {
    try {
      final value = await load();
      await put(key, value);
      return value;
    } catch (e) {
      final saved = isNetworkError(e) ? await read<T>(key) : null;
      if (saved == null) rethrow;
      return saved;
    }
  }

  Future<void> put(String key, Object? value) async {
    final f = _file(key);
    if (f == null) return;
    try {
      // Écrit à côté puis remplacé : une coupure ne laisse pas un fichier à moitié écrit.
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(value), flush: true);
      await tmp.rename(f.path);
    } catch (e) {
      debugPrint('Copie hors ligne de $key : $e');
    }
  }

  Future<T?> read<T>(String key) async {
    final f = _file(key);
    if (f == null) return null;
    try {
      return await f.exists() ? jsonDecode(await f.readAsString()) as T : null;
    } catch (_) {
      return null;
    }
  }

  /// Fichier gardé tel quel (plan d'un site). [version] change avec lui : la copie sert sans redemander, l'ancienne est effacée.
  Future<Uint8List> bytes(String key, String version, Future<Uint8List> Function() load) async {
    final d = _dir;
    if (d == null) return load();
    final name = '$key.${version.replaceAll(RegExp('[^A-Za-z0-9]'), '')}.bin', f = File('${d.path}${Platform.pathSeparator}$name');
    try {
      if (await f.exists()) return await f.readAsBytes();
    } catch (_) {}
    final data = await load();
    try {
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsBytes(data, flush: true);
      await tmp.rename(f.path);
      await for (final old in d.list()) {
        final n = old.uri.pathSegments.last;
        if (n.startsWith('$key.') && n.endsWith('.bin') && n != name) await old.delete();
      }
    } catch (e) {
      debugPrint('Copie hors ligne de $key : $e');
    }
    return data;
  }

  bool get isOpen => _dir != null;

  /// Date de la dernière copie, pour dire de quand datent les données.
  Future<DateTime?> savedAt(String key) async {
    final f = _file(key);
    return f != null && await f.exists() ? f.lastModified() : null;
  }

  Future<void> clear() async {
    final d = _dir;
    if (d == null) return;
    try {
      await for (final f in d.list()) {
        await f.delete();
      }
    } catch (_) {}
  }
}
