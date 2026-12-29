import 'dart:convert';

import '../../core/api_client.dart';
import '../../core/device.dart';

/// Abonnement aux alertes donné par l'icône « Alertes » de l'écran d'accueil : `safelens://push?d=…`.
/// Apple ne laisse pas une application signée gratuitement recevoir ses notifications ; une page de l'écran d'accueil, oui.
class PhoneLink {
  PhoneLink(this.api);

  final ApiClient api;

  /// Abonnement contenu dans le lien, ou nul s'il est abîmé. Le serveur vérifie qu'il mène bien chez Apple, Google, Mozilla ou Microsoft.
  static Map<String, dynamic>? read(Uri link) {
    try {
      final j = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(link.queryParameters['d']!)))) as Map<String, dynamic>;
      final keys = j['keys'] as Map<String, dynamic>;
      return {
        'endpoint': j['endpoint'] as String,
        'keys': {'p256dh': keys['p256dh'] as String, 'auth': keys['auth'] as String},
      };
    } catch (_) {
      return null;
    }
  }

  /// Ce téléphone sonne pour cette personne. Rend l'état des alertes.
  Future<Map<String, dynamic>> link(Map<String, dynamic> subscription, String userId) async {
    final state = await api.post('/notifications/phone/devices', {...subscription, 'name': await Device.name()});
    await _keep({'subscription': subscription, 'user': userId, 'device': state['device']});
    return state;
  }

  /// Après une connexion : le téléphone, relié pour la personne précédente ou délié à la déconnexion, sonne pour celle-ci.
  Future<void> resume(String userId) async {
    final kept = await _kept();
    if (kept == null || kept['user'] == userId) return;
    await link(kept['subscription'] as Map<String, dynamic>, userId);
  }

  /// Déconnexion : rend l'identifiant à délier sur le serveur.
  Future<String?> release() async {
    final kept = await _kept();
    if (kept == null || kept['user'] == null) return null;
    await _keep({'subscription': kept['subscription']});
    return kept['device'] as String?;
  }

  /// Identifiant de ce téléphone parmi ceux du compte.
  Future<String?> device() async => (await _kept())?['device'] as String?;

  Future<Map<String, dynamic>> unlink(String id) async {
    final state = await api.delete('/notifications/phone/devices/$id');
    if (await device() == id) await api.tokens.writePhone(null).catchError((_) {});
    return state;
  }

  Future<Map<String, dynamic>?> _kept() async {
    try {
      final text = await api.tokens.readPhone();
      return text == null ? null : jsonDecode(text) as Map<String, dynamic>;
    } catch (_) {
      return null; // trousseau indisponible : les alertes marchent, seul « ce téléphone » ne se reconnaît pas
    }
  }

  Future<void> _keep(Map<String, dynamic> value) => api.tokens.writePhone(jsonEncode(value)).catchError((_) {});
}
