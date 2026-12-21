import 'package:flutter/foundation.dart';
import '../../core/i18n.dart';

import '../../core/api_client.dart';
import 'user.dart';

enum AuthStatus { unknown, authenticated, unauthenticated }

/// État de connexion de l'application.
class AuthController extends ChangeNotifier {
  AuthController(this._api) {
    _api.onUnauthorized = () => logout();
  }

  final ApiClient _api;

  AuthStatus status = AuthStatus.unknown;
  User? user;

  /// Au démarrage : reprend la session si un jeton valide est stocké.
  Future<void> restore() async {
    try {
      final token = await _api.tokens.read().timeout(const Duration(seconds: 5));
      if (token == null) {
        _set(AuthStatus.unauthenticated);
        return;
      }
      user = User.fromJson(await _api.get('/auth/me'));
      _set(AuthStatus.authenticated);
    } on ApiException catch (e) {
      // Hors ligne : on garde la session, l'inspecteur doit pouvoir travailler sans réseau.
      if (e.statusCode == null) {
        _set(AuthStatus.authenticated);
      } else {
        await logout();
      }
    } catch (_) {
      // Stockage illisible, délai dépassé… : jamais bloqué sur l'écran de démarrage.
      await _api.tokens.clear().catchError((_) {});
      user = null;
      _set(AuthStatus.unauthenticated);
    }
  }

  /// Lève [ApiException] avec un message affichable en cas d'échec.
  Future<void> login(String email, String password) async {
    final res = await _api.post('/auth/login', {'email': email, 'password': password});
    await _api.tokens.write(res['accessToken'] as String);
    final me = User.fromJson(await _api.get('/auth/me'));
    if (!mobileRoles.contains(me.role)) {
      await _api.tokens.clear();
      throw ApiException(tr('Ce compte utilise le back-office web SafeLens.'));
    }
    user = me;
    _set(AuthStatus.authenticated);
  }

  Future<void> logout() async {
    await _api.tokens.clear();
    user = null;
    _set(AuthStatus.unauthenticated);
  }

  void _set(AuthStatus s) {
    status = s;
    notifyListeners();
  }
}
