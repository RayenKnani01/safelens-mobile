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

  /// Ouvre une page https dans le navigateur.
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

  /// [alertTapped] : l'utilisateur a touché une bannière, dont voici l'identifiant. [linkOpened] : un lien « safelens:// » attend (voir [takeLink]).
  /// [sync] : l'iPhone accorde un moment en arrière-plan pour envoyer les rapports en attente ; il attend la fin de l'appel. Répond vrai quand tout est parti.
  static void listen({required void Function(String? id) alertTapped, required void Function() linkOpened, required Future<bool> Function() sync}) =>
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'alertTapped') alertTapped(call.arguments as String?);
        if (call.method == 'linkOpened') linkOpened();
        return call.method == 'syncNow' ? await sync() : null;
      });

  /// Lien qui a ouvert l'application, une seule fois. Le téléphone le garde si DerrickSafe démarre à peine ou attend la connexion.
  static Future<Uri?> takeLink() async {
    try {
      return Uri.tryParse(await _channel.invokeMethod<String>('takeLink') ?? '');
    } catch (_) {
      return null;
    }
  }

  static void stopListening() => _channel.setMethodCallHandler(null);

  /// Des rapports attendent : demande à l'iPhone de réveiller l'application quand le réseau revient.
  static Future<void> syncLater() async {
    try {
      await _channel.invokeMethod<void>('syncLater');
    } catch (_) {} // Android : l'envoi reprend à l'ouverture
  }
}
