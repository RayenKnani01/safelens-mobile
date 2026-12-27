import 'package:flutter/services.dart';

/// Ce que l'application demande au téléphone (voir MainActivity.kt et AppDelegate.swift).
class Device {
  static const _channel = MethodChannel('safelens/device');

  /// Modèle du téléphone, pour la liste des appareils connectés. Ne retarde jamais la connexion.
  static Future<String> name() async {
    try {
      return await _channel.invokeMethod<String>('name').timeout(const Duration(seconds: 1)) ?? 'Application mobile';
    } catch (_) {
      return 'Application mobile';
    }
  }

  /// Ajoute SafeLens à l'application d'authentification installée ; faux s'il n'y en a pas.
  static Future<bool> openAuthenticator(String otpauthUrl) async {
    try {
      return await _channel.invokeMethod<bool>('openAuthenticator', {'url': otpauthUrl}) ?? false;
    } catch (_) {
      return false;
    }
  }
}
