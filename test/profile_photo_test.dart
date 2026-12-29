import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:safelens_mobile/core/api_client.dart';
import 'package:safelens_mobile/core/avatar.dart';
import 'package:safelens_mobile/core/crop_screen.dart';
import 'package:safelens_mobile/core/i18n.dart';
import 'package:safelens_mobile/core/offline_cache.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/features/auth/account_screen.dart';
import 'package:safelens_mobile/features/auth/auth_controller.dart';
import 'package:safelens_mobile/features/auth/user.dart';

import 'accounts_test.dart' show FakeApi, meJson;

/// Quatre bandes de couleur, du haut vers le bas : on voit ce qui a été gardé, et dans quel sens.
final _bands = [img.ColorRgb8(220, 30, 30), img.ColorRgb8(30, 160, 60), img.ColorRgb8(30, 60, 200), img.ColorRgb8(240, 200, 30)];
img.Image _striped(int w, int h) {
  final i = img.Image(width: w, height: h);
  for (final p in i) {
    p.set(_bands[p.y * 4 ~/ h]);
  }
  return i;
}

/// Comme un téléphone tenu debout : l'image est enregistrée couchée, avec la consigne de la tourner.
Uint8List _phonePhoto() {
  final i = img.copyRotate(_striped(600, 800), angle: -90)..exif.imageIfd.orientation = 6;
  i.exif.imageIfd['Model'] = 'iPhone 15';
  return img.encodeJpg(i);
}

int _band(img.Image i, int x, int y) {
  final p = i.getPixel(x, y);
  num far(img.Color c) => (c.r - p.r).abs() + (c.g - p.g).abs() + (c.b - p.b).abs();
  final d = [for (final b in _bands) far(b)];
  final best = d.reduce((a, b) => a < b ? a : b);
  expect(best, lessThan(60), reason: 'couleur inattendue en $x,$y : ${p.r},${p.g},${p.b}');
  return d.indexOf(best);
}

class PhotoApi extends FakeApi {
  Uint8List? stored;
  int version = 0;
  bool down = false;
  int downloads = 0;

  Map<String, dynamic> get me => {...meJson, 'photo': stored == null ? null : '/users/u1/photo?v=$version'};
  void _network() => down ? throw ApiException('Serveur injoignable.') : null;

  @override
  Future<Map<String, dynamic>> get(String path) async {
    _network();
    return path == '/auth/me' ? me : await super.get(path);
  }

  @override
  Future<Map<String, dynamic>> uploadBytes(String path, Uint8List data, {required String filename, required String contentType}) async {
    _network();
    expect((path, contentType), ('/auth/me/photo', 'image/jpeg'));
    stored = data;
    version++;
    return me;
  }

  @override
  Future<Map<String, dynamic>> delete(String path) async {
    if (path != '/auth/me/photo') return super.delete(path);
    _network();
    stored = null;
    return me;
  }

  @override
  Future<Uint8List> bytes(String path) async {
    _network();
    downloads++;
    return stored!;
  }
}

class _Picker extends ImagePicker {
  _Picker(this.data);
  final Uint8List? data;
  ImageSource? asked;

  @override
  Future<XFile?> pickImage({required ImageSource source, double? maxWidth, double? maxHeight, int? imageQuality, CameraDevice preferredCameraDevice = CameraDevice.rear, bool requestFullMetadata = true}) async {
    asked = source;
    if (data == null) throw PlatformException(code: 'camera_access_denied');
    return XFile.fromData(data!);
  }
}

void main() {
  setUp(() => AppSettings.instance.reset());

  /// Le décodage d'image se fait hors du temps simulé des tests.
  Future<void> until(WidgetTester t, bool Function() ok) async {
    for (var i = 0; i < 60 && !ok(); i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(ok(), isTrue);
  }

  bool seen(Finder f) => f.evaluate().isNotEmpty;
  final save = find.byKey(const Key('crop-save'));

  Future<img.Image> crop(WidgetTester t, Uint8List data, [Future<void> Function(Rect frame)? act]) async {
    Uint8List? out;
    t.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(key: UniqueKey(), theme: SafeLensTheme.light, home: CropScreen(data: data, onSave: (j) async => out = j)));
    await until(t, () => seen(save));
    if (act != null) {
      await act(t.getRect(find.byKey(const Key('crop'))));
      await t.pumpAndSettle();
    }
    await t.tap(save);
    await until(t, () => out != null);
    final jpeg = out!;
    expect(jpeg.length, lessThan(150 * 1024));
    expect(latin1.decode(jpeg).contains('iPhone'), isFalse);
    final i = img.decodeJpg(jpeg)!;
    expect((i.width, i.height), (photoSide, photoSide));
    expect(i.exif.imageIfd.orientation ?? 1, 1);
    return i;
  }

  testWidgets('photo de téléphone : droite, centrée, sans information cachée', (t) async {
    final i = await crop(t, _phonePhoto());
    // Au centre d'une image 600 × 800, on garde de 100 à 700 : un bout du rouge en haut, un bout du jaune en bas.
    expect([_band(i, 256, 40), _band(i, 256, 170), _band(i, 256, 340), _band(i, 256, 480)], [0, 1, 2, 3]);
  });

  testWidgets('déplacer et zoomer change ce qui est gardé, sans jamais laisser de vide', (t) async {
    // Tirée très loin vers le bas : le haut de la photo, collé au bord.
    var i = await crop(t, _phonePhoto(), (f) => t.dragFrom(f.center, const Offset(0, 900)));
    expect([_band(i, 5, 5), _band(i, 256, 160), _band(i, 256, 500)], [0, 0, 2]);
    // Curseur au maximum : quatre fois plus près, toujours au centre.
    i = await crop(t, _phonePhoto(), (f) async {
      final s = t.getRect(find.byKey(const Key('crop-zoom')));
      await t.dragFrom(Offset(s.left + 24, s.center.dy), Offset(s.width, 0));
    });
    expect({for (final y in [5, 200]) _band(i, 256, y)}, {1});
    expect({for (final y in [320, 505]) _band(i, 256, y)}, {2});
    // Puis dans un coin : pas de bord blanc.
    i = await crop(t, _phonePhoto(), (f) async {
      final s = t.getRect(find.byKey(const Key('crop-zoom')));
      await t.dragFrom(Offset(s.left + 24, s.center.dy), Offset(s.width / 2, 0));
      await t.pump();
      for (var k = 0; k < 6; k++) {
        await t.dragFrom(f.center, const Offset(-170, -170));
      }
    });
    expect(_band(i, 506, 506), 3);
    expect(_band(i, 5, 5), greaterThan(0));
  });

  testWidgets('image illisible : une phrase, pas de bouton', (t) async {
    await t.pumpWidget(MaterialApp(theme: SafeLensTheme.light, home: CropScreen(data: Uint8List.fromList(List.filled(300, 7)), onSave: (_) async {})));
    await until(t, () => seen(find.textContaining('ne s’ouvre pas')));
    expect(save, findsNothing);
    await t.pump(const Duration(seconds: 1));
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('mon compte : ajouter, réseau coupé, réessayer, supprimer (${platform.name})', (t) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        t.view
          ..physicalSize = const Size(393, 852)
          ..devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final api = PhotoApi(), picker = _Picker(_phonePhoto());
        final auth = AuthController(api)..user = User.fromJson(meJson);
        await t.pumpWidget(MaterialApp(theme: SafeLensTheme.light, home: AccountScreen(auth: auth, picker: picker)));
        await t.pumpAndSettle();
        final card = find.byKey(const Key('profile-photo'));
        expect(find.text('SB'), findsOneWidget);
        await t.tap(card);
        await t.pumpAndSettle();
        expect(find.text('Supprimer la photo'), findsNothing);
        await t.tap(find.text('Prendre une photo'));
        await until(t, () => seen(save));
        expect(picker.asked, ImageSource.camera);
        await t.pumpAndSettle();

        api.down = true;
        await t.tap(save);
        await until(t, () => seen(find.text('Serveur injoignable.')));
        expect(save, findsOneWidget, reason: 'le cadrage n’est pas perdu');
        api.down = false;
        await t.pumpAndSettle();
        await t.tap(save);
        await until(t, () => !seen(save) && seen(find.text('Photo enregistrée')));
        await t.pumpAndSettle();
        expect(auth.photo, api.stored);
        expect(find.descendant(of: find.byType(Avatar), matching: find.byType(Image)), findsOneWidget);

        await t.tap(card);
        await t.pumpAndSettle();
        await t.tap(find.text('Supprimer la photo'));
        await t.pumpAndSettle();
        expect(auth.photo, isNull);
        expect(find.text('SB'), findsOneWidget);
        expect(find.text('Ajouter une photo'), findsOneWidget);
        await t.pumpWidget(const SizedBox());
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets('accès refusé à l’appareil photo : une phrase claire', (t) async {
    final auth = AuthController(PhotoApi())..user = User.fromJson(meJson);
    await t.pumpWidget(MaterialApp(theme: SafeLensTheme.light, home: AccountScreen(auth: auth, picker: _Picker(null))));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('profile-photo')));
    await t.tap(find.byKey(const Key('profile-photo')));
    await t.pumpAndSettle();
    await t.tap(find.text('Prendre une photo'));
    await t.pumpAndSettle();
    expect(find.textContaining('Accès refusé'), findsOneWidget);
  });

  testWidgets('petit écran, grand texte, trois langues : rien ne déborde', (t) async {
    for (final lang in AppLang.values) {
      AppSettings.instance.setLang(lang).ignore();
      t.view
        ..physicalSize = const Size(320, 568)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      Widget wrap(Widget w) => MaterialApp(
          key: UniqueKey(),
          theme: SafeLensTheme.light,
          home: Directionality(
              textDirection: lang.rtl ? TextDirection.rtl : TextDirection.ltr,
              child: MediaQuery(data: const MediaQueryData(size: Size(320, 568), textScaler: TextScaler.linear(1.3)), child: w)));
      await t.pumpWidget(wrap(CropScreen(data: _phonePhoto(), onSave: (_) async {})));
      await until(t, () => seen(save));
      expect(t.takeException(), isNull);
      await t.pumpWidget(wrap(AccountScreen(auth: AuthController(PhotoApi())..user = User.fromJson(meJson))));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }
  });

  group('photo gardée sur le téléphone', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('photo');
      await OfflineCache.instance.open(dir);
    });
    tearDown(() async {
      OfflineCache.instance.close();
      await dir.delete(recursive: true);
    });
    Future<void> soon() => Future<void>.delayed(const Duration(milliseconds: 80));

    test('affichée sans réseau, reçue une seule fois, renouvelée quand elle change, effacée à la déconnexion', () async {
      final api = PhotoApi()..stored = Uint8List.fromList([1, 2, 3]);
      api.store.token = 'jeton';
      final first = AuthController(api);
      await first.restore();
      await soon();
      expect(first.photo, [1, 2, 3]);
      expect(api.downloads, 1);

      api.down = true;
      final offline = AuthController(api);
      await offline.restore();
      expect(offline.photo, [1, 2, 3], reason: 'sans réseau');

      api
        ..down = false
        ..stored = Uint8List.fromList([9])
        ..version = 5; // changée depuis le site web
      final later = AuthController(api);
      await later.restore();
      await soon();
      expect(later.photo, [9]);
      expect(api.downloads, 2);

      await later.logout();
      await soon();
      expect(later.photo, isNull);
      expect(dir.listSync(recursive: true).whereType<File>(), isEmpty);
    });
  });
}
