import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api_client.dart';

/// Adresse du serveur, choisie dans l'application : sur un vrai téléphone, celle de l'ordinateur change avec le réseau.
class ServerAddress {
  ServerAddress({FlutterSecureStorage? storage, this.probe = isSafeLens, this.neighbours = _neighbours})
      : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'safelens.server';
  static const _port = 3000;
  final FlutterSecureStorage _storage;

  /// Un serveur DerrickSafe répond-il à cette adresse ?
  final Future<bool> Function(String url) probe;

  /// Adresses du même réseau Wi-Fi.
  final Future<List<String>> Function() neighbours;

  /// L'adresse par défaut ne marche que dans l'émulateur Android.
  static bool unusable(String url) => url.contains('10.0.2.2') && defaultTargetPlatform == TargetPlatform.iOS;

  /// Au démarrage : reprend l'adresse choisie.
  Future<void> apply(ApiClient api) async {
    try {
      final saved = await _storage.read(key: _key);
      if (saved != null) api.dio.options.baseUrl = saved;
    } catch (_) {}
  }

  Future<void> save(ApiClient api, String url) async {
    api.dio.options.baseUrl = url;
    await _storage.write(key: _key, value: url);
  }

  /// « 192.168.1.194 » → « http://192.168.1.194:3000 » ; null si ce n'est pas une adresse.
  static String? normalize(String text) {
    final t = text.trim().replaceAll(RegExp(r'/+$'), '');
    if (t.isEmpty || t.endsWith(':') || t.contains(RegExp(r'\s'))) return null;
    final u = Uri.tryParse(t.contains('://') ? t : 'http://$t');
    if (u == null || !const {'http', 'https'}.contains(u.scheme) || !RegExp(r'^[\w.-]+$').hasMatch(u.host)) return null;
    return u.scheme == 'https' || u.hasPort ? '${u.scheme}://${u.host}${u.hasPort ? ':${u.port}' : ''}' : 'http://${u.host}:$_port';
  }

  static Future<bool> isSafeLens(String url) async {
    final client = HttpClient()..connectionTimeout = const Duration(milliseconds: 1500);
    try {
      final res = await (await client.getUrl(Uri.parse('$url/health'))).close().timeout(const Duration(seconds: 3));
      final body = jsonDecode(await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 3)));
      return body is Map && body['service'] == 'safelens-api';
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Cherche le serveur sur le réseau Wi-Fi du téléphone, par groupes de 32 adresses.
  Future<String?> search() async {
    final all = await neighbours();
    for (var i = 0; i < all.length; i += 32) {
      final urls = all.skip(i).take(32).map((ip) => 'http://$ip:$_port').toList();
      final found = await Future.wait(urls.map((u) async => await probe(u) ? u : null));
      final hit = found.whereType<String>().firstOrNull;
      if (hit != null) return hit;
    }
    return null;
  }

  static Future<List<String>> _neighbours() async {
    final mine = [
      for (final n in await NetworkInterface.list(type: InternetAddressType.IPv4))
        for (final a in n.addresses)
          if (isPrivate(a.address)) a.address,
    ];
    return [for (final ip in mine) ...sameNetwork(ip)];
  }

  static bool isPrivate(String ip) => RegExp(r'^(192\.168|10\.\d+|172\.(1[6-9]|2\d|3[01]))\.').hasMatch(ip);

  /// Les 253 autres adresses, les plus proches d'abord : la box les donne souvent à la suite.
  static List<String> sameNetwork(String ip) {
    final cut = ip.lastIndexOf('.');
    final base = ip.substring(0, cut), me = int.parse(ip.substring(cut + 1));
    final others = [for (var n = 1; n < 255; n++) if (n != me) n]..sort((a, b) => (a - me).abs().compareTo((b - me).abs()));
    return [for (final n in others) '$base.$n'];
  }
}
