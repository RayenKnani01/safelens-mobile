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

  /// Ouvre une page https (site ou magasin d'applications).
  static Future<bool> openLink(String url) async {
    try {
      return await _channel.invokeMethod<bool>('openLink', {'url': url}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Demande l'accord pour les alertes la première fois ; ensuite, répond sans rien afficher.
  static Future<bool> alertsAllowed() async {
    try {
      return await _channel.invokeMethod<bool>('alertsAllowed') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Bannière du système, même application ouverte.
  static Future<void> alert({required String id, required String title, required String body}) async {
    try {
      await _channel.invokeMethod<void>('alert', {'id': id, 'title': title, 'body': body});
    } catch (_) {}
  }

  static Future<void> clearAlerts() async {
    try {
      await _channel.invokeMethod<void>('clearAlerts');
    } catch (_) {}
  }

  /// [open] est appelé quand l'utilisateur touche une bannière.
  static void onAlertTapped(void Function()? open) =>
      _channel.setMethodCallHandler(open == null ? null : (call) async => call.method == 'alertTapped' ? open() : null);
}
