import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/api_client.dart';
import 'incident.dart';
import 'incidents_repository.dart';

/// Rapport en attente d'envoi (pas de réseau sur le terrain).
class OutboxEntry {
  OutboxEntry({required this.draft, this.aiFields = const [], DateTime? queuedAt, this.lastError, this.owner})
      : queuedAt = queuedAt ?? DateTime.now();

  final IncidentDraft draft;
  final List<String> aiFields;
  final DateTime queuedAt;

  /// Qui l'a écrit : sur un téléphone partagé, un rapport ne part jamais au nom d'un autre.
  final String? owner;
  /// Refus du serveur (pas une coupure réseau) : l'inspecteur doit corriger le rapport.
  String? lastError;

  Map<String, dynamic> toJson() => {
        'draft': draft.toJson(),
        'aiFields': aiFields,
        'queuedAt': queuedAt.toUtc().toIso8601String(),
        'lastError': lastError,
        'owner': owner,
      };

  factory OutboxEntry.fromJson(Map<String, dynamic> j) => OutboxEntry(
        draft: IncidentDraft.fromJson(j['draft'] as Map<String, dynamic>),
        aiFields: ((j['aiFields'] as List?) ?? const []).cast<String>(),
        queuedAt: DateTime.tryParse(j['queuedAt'] as String? ?? '')?.toLocal(),
        lastError: j['lastError'] as String?,
        owner: j['owner'] as String?,
      );
}

/// File d'attente des rapports enregistrés hors ligne, envoyés automatiquement au retour du réseau.
/// Les photos et la note sont copiées dans le dossier de l'application (le cache peut être vidé).
class Outbox extends ChangeNotifier {
  Outbox(this.repository, {Future<Directory> Function()? baseDir}) : _baseDir = baseDir ?? getApplicationDocumentsDirectory;

  final IncidentsRepository repository;
  final Future<Directory> Function() _baseDir;
  final List<OutboxEntry> _entries = [];
  bool _loaded = false;
  bool _flushing = false;

  /// Compte connecté (null : pas encore connu).
  String? get owner => _owner;
  String? _owner;
  set owner(String? id) {
    if (id == _owner) return;
    _owner = id;
    notifyListeners();
  }

  bool _mine(OutboxEntry e) => e.owner == null || _owner == null || e.owner == _owner;

  List<OutboxEntry> get entries => List.unmodifiable(_entries.where(_mine));
  bool get flushing => _flushing;
  int get pending => _entries.where(_mine).length;

  Future<Directory> _dir() async {
    final d = Directory('${(await _baseDir()).path}${Platform.pathSeparator}outbox');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<File> _index() async => File('${(await _dir()).path}${Platform.pathSeparator}outbox.json');

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = await _index();
      if (await f.exists()) {
        final list = jsonDecode(await f.readAsString()) as List;
        final root = (await _dir()).path;
        _entries
          ..clear()
          ..addAll(list.map((j) => OutboxEntry.fromJson(_relocate(j as Map<String, dynamic>, root))));
      }
    } catch (e) {
      debugPrint('Outbox illisible : $e');
    }
    notifyListeners();
  }

  /// Sur iPhone, le dossier de l'application change de nom à chaque mise à jour : les fichiers y sont toujours, sous un autre chemin.
  static Map<String, dynamic> _relocate(Map<String, dynamic> entry, String root) {
    String here(String path) {
      final inside = RegExp(r'[\\/]outbox[\\/](.+)$').firstMatch(path)?[1];
      return inside == null || path.startsWith(root) ? path : '$root${Platform.pathSeparator}$inside';
    }

    final d = entry['draft'] as Map<String, dynamic>;
    return {
      ...entry,
      'draft': {
        ...d,
        'photoPaths': [for (final p in (d['photoPaths'] as List? ?? const [])) here(p as String)],
        'audioPath': d['audioPath'] == null ? null : here(d['audioPath'] as String),
        'uploaded': {for (final e in ((d['uploaded'] as Map?) ?? const {}).entries) here(e.key as String): e.value},
      },
    };
  }

  Future<void> _save() async {
    final f = await _index();
    await f.writeAsString(jsonEncode(_entries.map((e) => e.toJson()).toList()));
  }

  /// Met le rapport de côté avec une copie de ses fichiers.
  Future<void> add(IncidentDraft d, {List<String> aiFields = const []}) async {
    await load();
    final folder = Directory('${(await _dir()).path}${Platform.pathSeparator}${d.clientUuid}');
    if (!await folder.exists()) await folder.create(recursive: true);
    final moved = <String, String>{};
    Future<String> keep(String path) async {
      if (path.startsWith(folder.path)) return path;
      final name = path.split(RegExp(r'[\\/]')).last;
      final target = '${folder.path}${Platform.pathSeparator}$name';
      try {
        await File(path).copy(target);
        moved[path] = target;
        return target;
      } catch (_) {
        return path; // fichier introuvable : on garde le chemin d'origine
      }
    }

    final oldAudioKey = d.audioKey;
    for (var k = 0; k < d.photoPaths.length; k++) {
      d.photoPaths[k] = await keep(d.photoPaths[k]);
    }
    if (d.audioPath != null) d.audioPath = await keep(d.audioPath!);
    // Fichiers déjà envoyés : on suit leur nouveau chemin pour ne pas les renvoyer.
    for (final e in d.uploaded.entries.toList()) {
      final newKey = e.key == oldAudioKey ? d.audioKey : moved[e.key];
      if (newKey != null && newKey != e.key) {
        d.uploaded.remove(e.key);
        d.uploaded[newKey] = e.value;
      }
    }
    _entries.removeWhere((x) => x.draft.clientUuid == d.clientUuid);
    _entries.add(OutboxEntry(draft: d, aiFields: aiFields, owner: _owner));
    await _save();
    notifyListeners();
  }

  Future<void> remove(OutboxEntry e) async {
    _entries.remove(e);
    await _save();
    await _deleteFiles(e.draft.clientUuid);
    notifyListeners();
  }

  /// Envoie ce qui peut l'être. S'arrête à la première coupure réseau. Retourne les rapports envoyés.
  Future<List<Incident>> flush() async {
    await load();
    if (_flushing || pending == 0) return const [];
    _flushing = true;
    notifyListeners();
    final sent = <Incident>[];
    try {
      for (final e in entries) {
        try {
          await _review(e.draft);
          final incident = await repository.send(e.draft, aiFields: e.aiFields, onStep: (_) {});
          sent.add(incident);
          _entries.remove(e);
          await _deleteFiles(e.draft.clientUuid);
        } catch (err) {
          if (isNetworkError(err)) break; // toujours hors ligne : on réessaiera plus tard
          e.lastError = '$err';
        } finally {
          await _save(); // l'avancement (brouillon créé, fichiers envoyés) est gardé
        }
      }
    } finally {
      _flushing = false;
      notifyListeners();
    }
    return sent;
  }

  /// Le serveur relit les photos et la note, pour que le superviseur ait la transcription et les dangers repérés.
  /// Ce que l'inspecteur a écrit reste tel quel. Sans ce service, le rapport part quand même.
  Future<void> _review(IncidentDraft d) async {
    if (!d.hasMedia) return;
    try {
      await repository.analyze(d, transcriptWait: const Duration(seconds: 60), aiWait: const Duration(seconds: 60));
    } catch (e) {
      if (isNetworkError(e)) rethrow;
    }
  }

  Future<void> _deleteFiles(String uuid) async {
    try {
      final folder = Directory('${(await _dir()).path}${Platform.pathSeparator}$uuid');
      if (await folder.exists()) await folder.delete(recursive: true);
    } catch (_) {}
  }
}
