// ignore_for_file: avoid_print
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/core/api_client.dart';
import 'package:safelens_mobile/core/offline_cache.dart';
import 'package:safelens_mobile/features/auth/auth_controller.dart';
import 'accounts_test.dart' show MemoryStorage;

void main() {
  test('chaîne réelle : application → serveur', () async {
    final dir = await Directory.systemTemp.createTemp('chaine');
    await OfflineCache.instance.open(dir);
    ApiClient api(MemoryStorage s) => ApiClient(tokens: s, dio: Dio(BaseOptions(baseUrl: 'http://localhost:3100')));
    final store = MemoryStorage(), a = AuthController(api(store));
    expect(await a.login('hse@safelens.tn', 'Demo@2026'), isNull);
    expect(a.user!.photo, isNull);
    final face = File('test/files/portrait-carre.jpg').readAsBytesSync();
    await a.setPhoto(face);
    print('envoyée ${face.length} octets → ${a.user!.photo}');
    await OfflineCache.instance.clear();
    final b = AuthController(api(store));
    await b.restore();
    await Future<void>.delayed(const Duration(milliseconds: 600));
    print('relue ${b.photo!.length} octets');
    expect(b.user!.photo, a.user!.photo);
    expect(b.photo!.sublist(0, 2), [0xff, 0xd8]);
    try {
      await b.api.uploadBytes('/auth/me/photo', face.sublist(0, 500), filename: 'x.jpg', contentType: 'image/jpeg');
      fail('acceptée');
    } on ApiException catch (e) {
      print('refus : ${e.message}');
    }
    await b.removePhoto();
    expect(b.photo, isNull);
    OfflineCache.instance.close();
    await dir.delete(recursive: true);
  });
}
