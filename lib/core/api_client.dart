import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'i18n.dart';

import 'token_storage.dart';

/// Adresse de l'API. 10.0.2.2 = la machine hôte depuis l'émulateur Android.
/// Téléphone réel : l'adresse se choisit sur l'écran de connexion (voir server_address.dart).
const String apiBaseUrl = String.fromEnvironment('API_URL', defaultValue: 'http://10.0.2.2:3000');

/// Erreur lisible par l'utilisateur.
class ApiException implements Exception {
  ApiException(this.message, {this.statusCode, this.code});
  final String message;
  final int? statusCode;

  /// Raison lisible par l'application : locked, bad_code, pending, mail_off…
  final String? code;

  @override
  String toString() => message;
}

/// Une coupure réseau (pas de réponse du serveur), par opposition à un refus.
bool isNetworkError(Object e) => e is ApiException && e.statusCode == null || e is SocketException || e is TimeoutException;

/// Note vocale enregistrée sans compression (secours quand l'encodeur du téléphone échoue).
bool isWav(String path) => path.toLowerCase().endsWith('.wav');

class ApiClient {
  ApiClient({required this.tokens, Dio? dio})
      : dio = dio ??
            Dio(BaseOptions(
              baseUrl: apiBaseUrl,
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 20),
            )) {
    this.dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) async {
        final token = await tokens.read();
        if (token != null) options.headers.putIfAbsent('Authorization', () => 'Bearer $token');
        handler.next(options);
      },
      onResponse: (response, handler) {
        online.value = true;
        handler.next(response);
      },
      onError: (error, handler) async {
        // Un refus du serveur prouve qu'il est joignable ; un arrêt demandé ou une réponse lente ne disent rien.
        if (error.type != DioExceptionType.cancel && error.type != DioExceptionType.receiveTimeout) online.value = error.response != null;
        if (error.response?.statusCode == 401 && error.requestOptions.extra['quiet'] != true) onUnauthorized?.call();
        handler.next(error);
      },
    ));
  }

  final Dio dio;
  final TokenStorage tokens;

  /// Le serveur a-t-il répondu la dernière fois ?
  final online = ValueNotifier<bool>(true);

  /// Appelé quand l'API répond 401 (session expirée).
  void Function()? onUnauthorized;

  Future<Map<String, dynamic>> get(String path) => _send(() => dio.get(path));

  /// GET d'une liste JSON (ex. /sites).
  Future<List<dynamic>> getList(String path) async {
    try {
      final res = await dio.get<dynamic>(path);
      final data = res.data;
      return data is List ? data : const [];
    } on DioException catch (e) {
      throw _toApiException(e);
    }
  }

  Future<Map<String, dynamic>> post(String path, Object? body) => _send(() => dio.post(path, data: body));

  Future<Map<String, dynamic>> patch(String path, Object? body) => _send(() => dio.patch(path, data: body));

  Future<Map<String, dynamic>> delete(String path) => _send(() => dio.delete(path));

  /// Envoi d'un fichier (champ multipart « file »).
  Future<Map<String, dynamic>> upload(String path, String filePath,
      {required String filename, required String contentType, Map<String, String> fields = const {}}) {
    return _send(() async => dio.post(
          path,
          data: FormData.fromMap({
            ...fields,
            'file': await MultipartFile.fromFile(filePath, filename: filename, contentType: DioMediaType.parse(contentType)),
          }),
          options: Options(sendTimeout: const Duration(minutes: 2), receiveTimeout: const Duration(minutes: 2)),
        ));
  }

  /// Envoi d'un fichier déjà en mémoire.
  Future<Map<String, dynamic>> uploadBytes(String path, Uint8List data, {required String filename, required String contentType}) => _send(() => dio.post(
        path,
        data: FormData.fromMap({'file': MultipartFile.fromBytes(data, filename: filename, contentType: DioMediaType.parse(contentType))}),
        options: Options(sendTimeout: const Duration(minutes: 1), receiveTimeout: const Duration(minutes: 1)),
      ));

  /// Contenu d'un fichier protégé.
  Future<Uint8List> bytes(String path) async {
    try {
      final r = await dio.get<List<int>>(path, options: Options(responseType: ResponseType.bytes));
      return Uint8List.fromList(r.data ?? const []);
    } on DioException catch (e) {
      throw _toApiException(e);
    }
  }

  /// Ferme une session sur le serveur ; hors ligne, elle expirera seule.
  Future<void> closeSession(String token, {String? phone}) async {
    Options as() => Options(headers: {'Authorization': 'Bearer $token'}, extra: {'quiet': true});
    try {
      // D'abord les alertes : une fois la session fermée, le serveur ne nous écouterait plus.
      if (phone != null) await dio.delete<dynamic>('/notifications/phone/devices/$phone', options: as());
    } catch (_) {}
    try {
      await dio.post<dynamic>('/auth/logout', options: as());
    } catch (_) {}
  }

  /// URL absolue d'un chemin d'API (pour afficher les photos).
  String absolute(String path) => '${dio.options.baseUrl}$path';

  /// En-têtes d'authentification (pour Image.network).
  Future<Map<String, String>> authHeaders() async {
    final token = await tokens.read();
    return token == null ? {} : {'Authorization': 'Bearer $token'};
  }

  Future<Map<String, dynamic>> _send(Future<Response<dynamic>> Function() call) async {
    try {
      final res = await call();
      final data = res.data;
      return data is Map<String, dynamic> ? data : <String, dynamic>{};
    } on DioException catch (e) {
      throw _toApiException(e);
    }
  }

  static ApiException _toApiException(DioException e) {
    final res = e.response;
    if (res == null) {
      return ApiException(tr('Serveur injoignable. Vérifiez la connexion et que l\'API est démarrée.'));
    }
    final data = res.data;
    var message = tr('Erreur {0}', [res.statusCode]);
    // NestJS : { statusCode, message, error } — message peut être une liste (validation)
    if (data is Map && data['message'] is String) {
      message = trServer(data['message'] as String);
    } else if (data is Map && data['message'] is List) {
      message = (data['message'] as List).map((m) => trServer('$m')).join(', ');
    }
    return ApiException(message, statusCode: res.statusCode, code: data is Map ? data['code'] as String? : null);
  }
}
