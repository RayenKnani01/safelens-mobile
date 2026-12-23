import '../../core/api_client.dart';
import '../../core/i18n.dart';
import 'user.dart';

/// Une demande de code en cours : envoyé par e-mail, ou lu dans l'application d'authentification.
class Challenge {
  const Challenge({required this.id, this.emailHint, this.totp = false});

  factory Challenge.fromJson(Map<String, dynamic> json) => Challenge(
        id: json['challengeId'] as String,
        emailHint: json['emailHint'] as String?,
        totp: json['method'] == 'totp',
      );

  final String id;
  final String? emailHint;
  final bool totp;
}

/// Un appareil connecté au compte.
class SessionInfo {
  const SessionInfo({required this.id, required this.deviceName, required this.mobile, required this.lastSeenAt, required this.current});

  factory SessionInfo.fromJson(Map<String, dynamic> json) => SessionInfo(
        id: json['id'] as String,
        deviceName: json['deviceName'] as String? ?? '',
        mobile: json['platform'] == 'mobile',
        lastSeenAt: DateTime.parse(json['lastSeenAt'] as String).toLocal(),
        current: json['current'] == true,
      );

  final String id;
  final String deviceName;
  final bool mobile;
  final DateTime lastSeenAt;
  final bool current;
}

/// Demande de compte, mot de passe oublié, invitation et réglages du compte.
class AccountApi {
  const AccountApi(this._api);

  final ApiClient _api;

  /// Demandes de compte ouvertes ? Vrai par défaut : le serveur redira non si besoin.
  Future<({bool signup, bool reset, List<String> domains})> options() async {
    final o = await _api.get('/auth/options');
    return (signup: o['signup'] != false, reset: o['reset'] != false, domains: ((o['domains'] as List?) ?? const []).cast<String>());
  }

  Future<void> resend(String challengeId) => _api.post('/auth/codes/resend', {'challengeId': challengeId});

  Future<Challenge> register({required String fullName, required String email, required String password, required Role role, String note = ''}) async =>
      Challenge.fromJson(await _api.post('/auth/register', {
        'fullName': fullName,
        'email': email,
        'password': password,
        'role': roleToApi(role),
        'note': note,
        'language': AppSettings.instance.lang.name,
      }));

  Future<void> verifyRegister(String challengeId, String code) =>
      _api.post('/auth/register/verify', {'challengeId': challengeId, 'code': code});

  Future<Challenge> forgot(String email) async => Challenge.fromJson(await _api.post('/auth/password/forgot', {'email': email}));

  Future<void> reset(String challengeId, String code, String password) =>
      _api.post('/auth/password/reset', {'challengeId': challengeId, 'code': code, 'password': password});

  Future<Role> acceptInvite(String email, String code, String password) async =>
      roleFromApi((await _api.post('/auth/invitation/accept', {'email': email, 'code': code, 'password': password}))['role'] as String);

  Future<User> rename(String fullName) async => User.fromJson(await _api.patch('/auth/me', {'fullName': fullName}));

  /// Langue des e-mails envoyés par le serveur.
  Future<void> setLanguage(String language) => _api.patch('/auth/me', {'language': language});

  Future<void> changePassword(String current, String next) =>
      _api.post('/auth/me/password', {'currentPassword': current, 'newPassword': next});

  Future<Challenge> changeEmail(String email, String password) async =>
      Challenge.fromJson(await _api.post('/auth/me/email', {'email': email, 'password': password}));

  Future<User> verifyEmail(String challengeId, String code) async =>
      User.fromJson(await _api.post('/auth/me/email/verify', {'challengeId': challengeId, 'code': code}));

  Future<({String secret, String url})> setupTotp(String password) async {
    final r = await _api.post('/auth/me/totp/setup', {'password': password});
    return (secret: r['secret'] as String, url: r['otpauthUrl'] as String);
  }

  /// Rend les codes de secours, affichés une seule fois.
  Future<List<String>> enableTotp(String code) async =>
      ((await _api.post('/auth/me/totp/enable', {'code': code}))['recoveryCodes'] as List).cast<String>();

  Future<void> disableTotp(String password) => _api.post('/auth/me/totp/disable', {'password': password});

  Future<List<SessionInfo>> sessions() async =>
      [for (final s in await _api.getList('/auth/me/sessions')) SessionInfo.fromJson(s as Map<String, dynamic>)];

  Future<void> closeSession(String id) => _api.delete('/auth/me/sessions/$id');

  Future<void> closeOthers() => _api.delete('/auth/me/sessions');
}
