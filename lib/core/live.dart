import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Liaison en direct avec le serveur (WebSocket). Il dit seulement ce qui a changé : « incidents », « permits »…
/// Les écrans ouverts relisent alors leurs données comme d'habitude. Coupée, elle revient d'elle-même.
class Live {
  Live({required this.url, required this.token, this.connect});

  /// L'adresse peut changer dans les réglages : relue à chaque connexion.
  final String Function() url;
  final Future<String?> Function() token;

  /// Pour les tests ; sinon, une vraie connexion (jamais pendant les tests d'écran).
  final Future<WebSocket> Function(String url)? connect;

  static const _retry = [1, 2, 5, 10, 30];

  /// Le serveur a fermé : session finie. Inutile d'insister, la prochaine requête ramènera à la connexion.
  static const _denied = 4401;

  final connected = ValueNotifier<bool>(false);
  final _listeners = <void Function(Set<String>? topics)>{};
  WebSocket? _socket;
  Timer? _timer;
  bool _wanted = false, _seen = false;
  int _tries = 0, _run = 0;

  /// [heard] reçoit ce qui a changé ; null : tout a pu changer (la liaison était coupée).
  void listen(void Function(Set<String>? topics) heard) => _listeners.add(heard);
  void unlisten(void Function(Set<String>? topics) heard) => _listeners.remove(heard);

  /// Prochain changement de ce sujet : pour ne pas attendre le tour suivant d'une relecture.
  Future<void> next(String topic) {
    final done = Completer<void>();
    late final void Function(Set<String>?) heard;
    heard = (t) {
      if (t != null && !t.contains(topic)) return;
      unlisten(heard);
      done.complete();
    };
    listen(heard);
    return done.future;
  }

  void start() {
    if (_wanted || (connect == null && Platform.environment.containsKey('FLUTTER_TEST'))) return;
    _wanted = true;
    unawaited(_open());
  }

  void stop() {
    _wanted = _seen = false;
    _drop();
  }

  /// Application rouverte ou réseau revenu : l'ancienne liaison est peut-être morte sans qu'on le sache.
  void refresh() {
    if (!_wanted) return;
    _tries = 0;
    _drop();
    unawaited(_open());
  }

  void _drop() {
    _run++; // une connexion en cours d'ouverture ne comptera plus
    _timer?.cancel();
    _socket?.close().ignore();
    _socket = null;
    connected.value = false;
  }

  Future<void> _open() async {
    final run = ++_run;
    _timer?.cancel();
    WebSocket? ws;
    int? code;
    try {
      final t = await token();
      if (t == null || run != _run) return;
      ws = await (connect ?? WebSocket.connect)(url()).timeout(const Duration(seconds: 10));
      if (run != _run) return ws.close().ignore();
      _socket = ws;
      ws.pingInterval = const Duration(seconds: 20); // un serveur disparu se voit en quelques secondes
      ws.add(jsonEncode({'token': t}));
      await for (final m in ws) {
        if (run != _run) return;
        _heard(m);
      }
      code = ws.closeCode;
    } catch (e) {
      debugPrint('Liaison en direct : $e');
    }
    if (run != _run) return;
    _socket = null;
    connected.value = false;
    if (!_wanted || code == _denied) return;
    _timer = Timer(Duration(seconds: _retry[_tries.clamp(0, _retry.length - 1)]), _open);
    _tries++;
  }

  void _heard(Object? message) {
    if (message is! String) return;
    final Object? j;
    try {
      j = jsonDecode(message);
    } on FormatException {
      return;
    }
    if (j is! Map) return;
    if (j['ready'] == true) {
      _tries = 0;
      connected.value = true;
      if (_seen) tell(null);
      _seen = true;
    }
    final changed = j['changed'];
    if (changed is List) tell({for (final t in changed) '$t'});
  }

  @visibleForTesting
  void tell(Set<String>? topics) {
    for (final l in [..._listeners]) {
      l(topics);
    }
  }
}

/// Un écran qui se relit tout seul quand le serveur annonce un changement, sans roue d'attente ni saut dans la page.
mixin LiveScreen<T extends StatefulWidget> on State<T> {
  Live get live;
  Set<String> get liveTopics;
  void onLive();

  Timer? _soon;

  void _heard(Set<String>? topics) {
    if (topics != null && !topics.any(liveTopics.contains)) return;
    // Plusieurs changements d'affilée : une seule relecture.
    _soon?.cancel();
    _soon = Timer(const Duration(milliseconds: 150), () => mounted ? onLive() : null);
  }

  @override
  void initState() {
    super.initState();
    live.listen(_heard);
  }

  @override
  void dispose() {
    live.unlisten(_heard);
    _soon?.cancel();
    super.dispose();
  }
}
