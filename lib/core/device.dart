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

  /// Ajoute DerrickSafe à l'application d'authentification installée ; faux s'il n'y en a pas.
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

  /// Compose un numéro ; l'utilisateur confirme l'appel.
  static Future<bool> call(String number) async {
    try {
      return await _channel.invokeMethod<bool>('call', {'number': number.replaceAll(RegExp(r'[^\d+]'), '')}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// « Réduire la transparence » de l'iPhone. Faux sur Android, qui n'a pas ce réglage.
  static Future<bool> reduceTransparency() async {
    try {
      return await _channel.invokeMethod<bool>('reduceTransparency') ?? false;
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

  /// Fait sonner un son de l'application en boucle, même téléphone en silencieux. Faux s'il n'a pas pu partir.
  static Future<bool> alarm(String asset) async {
    try {
      return await _channel.invokeMethod<bool>('alarm', {'asset': asset}) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> alarmStop() async {
    try {
      await _channel.invokeMethod<void>('alarmStop');
    } catch (_) {}
  }

  static Future<void> clearAlerts() async {
    try {
      await _channel.invokeMethod<void>('clearAlerts');
    } catch (_) {}
  }

  /// Nombre d'alertes non lues sur l'icône de l'iPhone. Android le déduit seul des notifications affichées.
  static Future<void> badge(int count) async {
    try {
      await _channel.invokeMethod<void>('badge', {'count': count});
    } catch (_) {}
  }

  /// [alertTapped] : l'utilisateur a touché une bannière, dont voici l'identifiant. [sync] : l'iPhone accorde un moment en arrière-plan
  /// pour envoyer les rapports en attente ; il attend la fin de l'appel. Répond vrai quand tout est parti.
  static void listen({required void Function(String? id) alertTapped, required Future<bool> Function() sync}) => _channel.setMethodCallHandler((call) async {
        if (call.method == 'alertTapped') alertTapped(call.arguments as String?);
        return call.method == 'syncNow' ? await sync() : null;
      });

  static void stopListening() => _channel.setMethodCallHandler(null);

  /// Des rapports attendent : demande à l'iPhone de réveiller l'application quand le réseau revient.
  static Future<void> syncLater() async {
    try {
      await _channel.invokeMethod<void>('syncLater');
    } catch (_) {} // Android : l'envoi reprend à l'ouverture
  }
}
