import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Stockage chiffré du jeton JWT (Keystore Android, trousseau de l'iPhone).
class TokenStorage {
  TokenStorage([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'safelens.token';
  final FlutterSecureStorage _storage;

  Future<String?> read() => _storage.read(key: _key);

  Future<void> write(String token) => _storage.write(key: _key, value: token);

  Future<void> clear() => _storage.delete(key: _key);

  static String _deviceKey(String email) => 'safelens.device.${email.trim().toLowerCase()}';

  /// Preuve que ce téléphone a déjà reçu un code pour cette adresse. Gardée après la déconnexion.
  Future<String?> readDevice(String email) => _storage.read(key: _deviceKey(email));

  Future<void> writeDevice(String email, String token) => _storage.write(key: _deviceKey(email), value: token);

  static const _phoneKey = 'safelens.push';

  /// Abonnement de ce téléphone aux alertes (voir PhoneLink). Gardé après la déconnexion : la prochaine personne n'a rien à refaire.
  Future<String?> readPhone() => _storage.read(key: _phoneKey);

  Future<void> writePhone(String? value) => value == null ? _storage.delete(key: _phoneKey) : _storage.write(key: _phoneKey, value: value);
}
