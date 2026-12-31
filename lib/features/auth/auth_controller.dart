import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import '../../core/i18n.dart';

import '../../core/api_client.dart';
import '../../core/device.dart';
import '../../core/offline_cache.dart';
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

  static const _me = 'me';

  AuthStatus status = AuthStatus.unknown;
  User? user;

  /// Photo de profil. Gardée sur le téléphone : affichée tout de suite, même sans réseau.
  Uint8List? photo;
  String? _photoPath;
  static const _photoKey = 'photo';

  /// Au démarrage : reprend la session si un jeton valide est stocké.
  Future<void> restore() async {
    try {
      final token = await _api.tokens.read().timeout(const Duration(seconds: 5));
      if (token == null) {
        _set(AuthStatus.unauthenticated);
        return;
      }
      // Profil déjà connu : on entre tout de suite, avec ou sans réseau, et le serveur confirme ensuite.
      final known = await OfflineCache.instance.read<Map<String, dynamic>>(_me);
      if (known != null) {
        user = User.fromJson(known);
        await _readPhoto();
        _set(AuthStatus.authenticated);
      }
      user = User.fromJson(await OfflineCache.instance.through(_me, () => _api.get('/auth/me')));
      _set(AuthStatus.authenticated);
      unawaited(_loadPhoto());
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
    final json = await _api.get('/auth/me');
    final me = User.fromJson(json);
    if (!mobileRoles.contains(me.role)) {
      await logout();
      throw ApiException(tr('Ce compte utilise le back-office web DerrickSafe.'), statusCode: 403);
    }
    user = me;
    await OfflineCache.instance.put(_me, json);
    _set(AuthStatus.authenticated);
    unawaited(_loadPhoto());
  }

  /// La copie du téléphone, si c'est bien celle du profil.
  Future<bool> _readPhoto() async {
    final path = user?.photo;
    if (path == null) return false;
    final kept = await OfflineCache.instance.read<Map<String, dynamic>>(_photoKey);
    if (kept == null || kept['path'] != path) return false;
    try {
      photo = base64Decode(kept['data'] as String);
      _photoPath = path;
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Met [photo] d'accord avec le profil. Sans réseau, les initiales restent.
  Future<void> _loadPhoto() async {
    final path = user?.photo;
    if (path == _photoPath) return;
    if (path == null) {
      photo = _photoPath = null;
      notifyListeners();
      return;
    }
    if (!await _readPhoto()) {
      try {
        final data = await _api.bytes(path);
        if (user?.photo != path) return; // changée ou déconnecté entre-temps
        await _keepPhoto(path, data);
      } catch (_) {
        return;
      }
    }
    notifyListeners();
  }

  Future<void> _keepPhoto(String path, Uint8List data) async {
    photo = data;
    _photoPath = path;
    await OfflineCache.instance.put(_photoKey, {'path': path, 'data': base64Encode(data)});
  }

  /// [jpeg] : carré, déjà cadré.
  Future<void> setPhoto(Uint8List jpeg) async {
    final json = await _api.uploadBytes('/auth/me/photo', jpeg, filename: 'profil.jpg', contentType: 'image/jpeg');
    user = User.fromJson(json);
    await OfflineCache.instance.put(_me, json);
    if (user!.photo case final path?) await _keepPhoto(path, jpeg);
    notifyListeners();
  }

  Future<void> removePhoto() async {
    final json = await _api.delete('/auth/me/photo');
    user = User.fromJson(json);
    photo = _photoPath = null;
    await OfflineCache.instance.put(_me, json);
    await OfflineCache.instance.put(_photoKey, null);
    notifyListeners();
  }

  /// Le profil a changé (nom, adresse, application d'authentification).
  void updateUser(User u) {
    user = u;
    notifyListeners();
    unawaited(_loadPhoto());
  }

  /// Rôle, sites ou photo changés ailleurs : l'application suit.
  Future<void> reload() async {
    if (status != AuthStatus.authenticated) return;
    try {
      final j = await _api.get('/auth/me');
      if (jsonEncode(j) == jsonEncode(await OfflineCache.instance.read<Map<String, dynamic>>(_me))) return;
      await OfflineCache.instance.put(_me, j);
      if (status == AuthStatus.authenticated) updateUser(User.fromJson(j));
    } catch (_) {} // hors ligne ; un compte fermé ramène de lui-même à la connexion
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
    await OfflineCache.instance.clear();
    user = null;
    photo = _photoPath = null;
    _set(AuthStatus.unauthenticated);
  }

  void _set(AuthStatus s) {
    status = s;
    notifyListeners();
  }
}
