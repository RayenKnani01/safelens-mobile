import 'dart:async';

import 'package:flutter/foundation.dart';
import '../../core/i18n.dart';

import '../../core/api_client.dart';
import '../../core/device.dart';
import 'account_api.dart';
import 'user.dart';

enum AuthStatus { unknown, authenticated, unauthenticated }

/// État de connexion de l'application.
class AuthController extends ChangeNotifier {
  AuthController(this._api) {
    _api.onUnauthorized = () => _forget();
  }

  final ApiClient _api;
  ApiClient get api => _api;

  /// Écrans de compte (demande, mot de passe oublié, réglages).
  late final account = AccountApi(_api);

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
      // Hors ligne ou serveur en panne : on garde la session, l'inspecteur doit pouvoir travailler sans réseau.
      if (e.statusCode == 401 || e.statusCode == 403) {
        await _forget();
      } else {
        _set(AuthStatus.authenticated);
      }
    } catch (_) {
      // Stockage illisible, délai dépassé… : jamais bloqué sur l'écran de démarrage.
      await _forget();
    }
  }

  /// Rend une demande de code sur un nouvel appareil, sinon la personne est connectée.
  /// Lève [ApiException] avec un message affichable en cas d'échec.
  Future<Challenge?> login(String email, String password) async {
    final res = await _api.post('/auth/login', {
      'email': email,
      'password': password,
      'deviceToken': await _device(email),
      'deviceName': await Device.name(),
      'platform': 'mobile',
    });
    if (res['otpRequired'] == true) return Challenge.fromJson(res);
    await _enter(res);
    return null;
  }

  Future<void> verifyLogin(String email, String challengeId, String code) async {
    final res = await _api.post('/auth/login/verify', {
      'challengeId': challengeId,
      'code': code,
      'deviceName': await Device.name(),
      'platform': 'mobile',
    });
    try {
      if (res['deviceToken'] case final String t) await _api.tokens.writeDevice(email, t);
    } catch (_) {
      // Sans ce jeton, un code sera redemandé la prochaine fois : rien de bloquant.
    }
    await _enter(res);
  }

  Future<String?> _device(String email) async {
    try {
      return await _api.tokens.readDevice(email);
    } catch (_) {
      return null;
    }
  }

  Future<void> _enter(Map<String, dynamic> res) async {
    await _api.tokens.write(res['accessToken'] as String);
    final me = User.fromJson(await _api.get('/auth/me'));
    if (!mobileRoles.contains(me.role)) {
      await logout();
      throw ApiException(tr('Ce compte utilise le back-office web SafeLens.'), statusCode: 403);
    }
    user = me;
    _set(AuthStatus.authenticated);
  }

  /// Le profil a changé (nom, adresse, application d'authentification).
  void updateUser(User u) {
    user = u;
    notifyListeners();
  }

  /// Ferme la session ici et sur le serveur.
  Future<void> logout() async {
    try {
      final token = await _api.tokens.read();
      if (token != null) unawaited(_api.closeSession(token));
    } catch (_) {}
    await _forget();
  }

  Future<void> _forget() async {
    await _api.tokens.clear().catchError((_) {});
    user = null;
    _set(AuthStatus.unauthenticated);
  }

  void _set(AuthStatus s) {
    status = s;
    notifyListeners();
  }
}
