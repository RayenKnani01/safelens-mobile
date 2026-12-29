import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/core/api_client.dart';
import 'package:safelens_mobile/core/i18n.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/core/token_storage.dart';
import 'package:safelens_mobile/features/auth/account_screen.dart';
import 'package:safelens_mobile/features/auth/auth_controller.dart';
import 'package:safelens_mobile/features/auth/auth_widgets.dart';
import 'package:safelens_mobile/features/auth/login_screen.dart';
import 'package:safelens_mobile/features/auth/user.dart';

class MemoryStorage extends TokenStorage {
  String? token;
  final devices = <String, String>{};

  @override
  Future<String?> read() async => token;
  @override
  Future<void> write(String t) async => token = t;
  @override
  Future<void> clear() async => token = null;
  @override
  Future<String?> readDevice(String email) async => devices[email];
  @override
  Future<void> writeDevice(String email, String t) async => devices[email] = t;
  String? phone;
  @override
  Future<String?> readPhone() async => phone;
  @override
  Future<void> writePhone(String? value) async => phone = value;
}

const meJson = {'id': 'u1', 'fullName': 'Sami Ben Ali', 'email': 'sami@etap.com.tn', 'role': 'inspector', 'siteId': null, 'totpEnabled': false};
const goodCode = '123456';

/// Serveur scénarisé : retient les appels et répond comme l'API.
class FakeApi extends ApiClient {
  FakeApi({this.method = 'email', this.role = 'inspector', this.signup = true}) : super(tokens: MemoryStorage());

  final String method;
  final String role;
  final bool signup;
  final calls = <(String, Map<String, dynamic>)>[];
  final closed = <String>[];
  MemoryStorage get store => tokens as MemoryStorage;
  Map<String, dynamic> body(String path) => calls.lastWhere((c) => c.$1 == path).$2;

  @override
  Future<Map<String, dynamic>> get(String path) async => switch (path) {
        '/auth/options' => {'signup': signup, 'reset': true, 'domains': ['etap.com.tn']},
        '/auth/me' => {...meJson, 'role': role},
        _ => {},
      };

  @override
  Future<List<dynamic>> getList(String path) async => [
        {'id': 's1', 'deviceName': 'Google Pixel 9 Pro XL', 'platform': 'mobile', 'lastSeenAt': '2026-12-23T08:00:00.000Z', 'current': true},
        if (closed.isEmpty) {'id': 's2', 'deviceName': 'Chrome · Windows', 'platform': 'web', 'lastSeenAt': '2026-12-22T08:00:00.000Z', 'current': false},
      ];

  @override
  Future<Map<String, dynamic>> post(String path, Object? body) async {
    final b = (body as Map?)?.cast<String, dynamic>() ?? {};
    calls.add((path, b));
    if (b.containsKey('code') && b['code'] != goodCode) throw ApiException(trServer('Code incorrect ou expiré'), statusCode: 400, code: 'bad_code');
    return switch (path) {
      '/auth/login' when b['password'] == 'faux' => throw ApiException(trServer('Email ou mot de passe incorrect'), statusCode: 401),
      '/auth/login' when b['deviceToken'] != null => {'accessToken': 'jeton'},
      '/auth/login' => {'otpRequired': true, 'challengeId': 'c1', 'method': method, 'emailHint': method == 'email' ? 'sa•••@etap.com.tn' : null},
      '/auth/login/verify' => {'accessToken': 'jeton', 'deviceToken': 'appareil'},
      '/auth/register' || '/auth/password/forgot' || '/auth/me/email' => {'challengeId': 'c2', 'emailHint': 'am•••@etap.com.tn'},
      '/auth/invitation/accept' => {'email': b['email'], 'role': role},
      '/auth/me/email/verify' => {...meJson, 'email': 'nouveau@etap.com.tn'},
      '/auth/me/totp/setup' => {'secret': 'ABCDEFGHIJKLMNOP', 'otpauthUrl': 'otpauth://totp/x'},
      '/auth/me/totp/enable' => {'recoveryCodes': ['AAAAA-11111', 'BBBBB-22222']},
      _ => {},
    };
  }

  @override
  Future<Map<String, dynamic>> patch(String path, Object? body) async {
    calls.add((path, (body as Map).cast()));
    return {...meJson, ...body.cast<String, dynamic>()};
  }

  @override
  Future<Map<String, dynamic>> delete(String path) async {
    closed.add(path);
    return {};
  }

  @override
  Future<void> closeSession(String token, {String? phone}) async => closed.add('logout:$token${phone == null ? '' : ':$phone'}');
}

void main() {
  setUp(() {
    AppSettings.instance.reset();
    TestWidgetsFlutterBinding.ensureInitialized()
        .defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('safelens/device'), (c) async => c.method == 'name' ? 'Google Pixel 9 Pro XL' : false);
  });
  tearDown(AppSettings.instance.reset);

  Future<void> wait(WidgetTester t, [int ms = 700]) async {
    for (var i = 0; i < ms ~/ 100; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<AuthController> open(WidgetTester t, FakeApi api, Widget Function(AuthController) screen) async {
    t.view
      ..physicalSize = const Size(412 * 2.0, 1100 * 2.0)
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final auth = AuthController(api);
    await t.pumpWidget(MaterialApp(theme: SafeLensTheme.light, home: screen(auth)));
    await wait(t);
    return auth;
  }

  Future<void> type(WidgetTester t, String key, String text) => t.enterText(find.byKey(Key(key)), text);
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.tap(f);
    await wait(t);
  }

  testWidgets('nouvel appareil : code demandé, puis plus jamais sur ce téléphone', (t) async {
    final api = FakeApi();
    final auth = await open(t, api, (a) => LoginScreen(auth: a));
    await type(t, 'email', 'sami@etap.com.tn');
    await type(t, 'password', 'Sami2026');
    await tap(t, find.byKey(const Key('submit')));
    expect(find.textContaining('sa•••@etap.com.tn'), findsOneWidget);
    expect(auth.status, isNot(AuthStatus.authenticated));

    await type(t, 'code', '000000'); // part tout seul au sixième chiffre
    await wait(t);
    expect(find.text('Code incorrect ou expiré'), findsOneWidget);
    await type(t, 'code', goodCode);
    await wait(t);
    expect(auth.status, AuthStatus.authenticated);
    expect(api.store.devices['sami@etap.com.tn'], 'appareil');
    expect(api.body('/auth/login')['deviceName'], 'Google Pixel 9 Pro XL');

    await auth.logout();
    expect(api.closed, ['logout:jeton']);
    expect(await auth.login('sami@etap.com.tn', 'Sami2026'), isNull);
    expect(auth.status, AuthStatus.authenticated);
    await t.pump(const Duration(seconds: 31)); // fin du compte à rebours
  });

  testWidgets('application d’authentification : code de secours possible', (t) async {
    final api = FakeApi(method: 'totp');
    await open(t, api, (a) => LoginScreen(auth: a));
    await type(t, 'email', 'sami@etap.com.tn');
    await type(t, 'password', 'Sami2026');
    await tap(t, find.byKey(const Key('submit')));
    expect(find.byKey(const Key('resend')), findsNothing);
    await tap(t, find.byKey(const Key('recovery')));
    await type(t, 'code', 'AAAAA-11111');
    await tap(t, find.byKey(const Key('verify')));
    expect(api.body('/auth/login/verify')['code'], 'AAAAA-11111');
  });

  test('un compte du back-office est refusé et sa session fermée', () async {
    final api = FakeApi(role: 'admin');
    final auth = AuthController(api);
    await expectLater(auth.verifyLogin('a@etap.com.tn', 'c1', goodCode), throwsA(isA<ApiException>()));
    expect(auth.status, AuthStatus.unauthenticated);
    expect(api.store.token, isNull);
    expect(api.closed, ['logout:jeton']);
  });

  testWidgets('demande de compte en arabe', (t) async {
    unawaited(AppSettings.instance.setLang(AppLang.ar));
    final api = FakeApi();
    await open(t, api, (a) => LoginScreen(auth: a));
    await tap(t, find.byKey(const Key('register')));
    expect(find.text('طلب حساب'), findsWidgets);
    await type(t, 'name', 'Amira Jlassi');
    await type(t, 'email', 'amira@etap.com.tn');
    await type(t, 'password', 'court');
    await tap(t, find.byKey(const Key('submit')));
    expect(api.calls, isEmpty); // mot de passe trop faible : rien n'est envoyé
    await type(t, 'password', 'Amira2026');
    await tap(t, find.byKey(const Key('submit')));
    expect(api.body('/auth/register'), containsPair('language', 'ar'));
    await type(t, 'code', '١٢٣٤٥٦'); // clavier arabe
    await wait(t, 300);
    expect(api.body('/auth/register/verify')['code'], goodCode);
    expect(find.text('أُرسل الطلب'), findsOneWidget);
    await wait(t, 3000);
    expect(find.byKey(const Key('register')), findsOneWidget); // retour à la connexion
    await t.pump(const Duration(seconds: 31));
  });

  testWidgets('demandes fermées : le lien disparaît', (t) async {
    await open(t, FakeApi(signup: false), (a) => LoginScreen(auth: a));
    expect(find.byKey(const Key('register')), findsNothing);
    expect(find.byKey(const Key('invitation')), findsOneWidget);
  });

  testWidgets('mot de passe oublié, puis invitation', (t) async {
    final api = FakeApi();
    await open(t, api, (a) => LoginScreen(auth: a));
    await type(t, 'email', 'amira@etap.com.tn');
    await tap(t, find.byKey(const Key('forgot')));
    await tap(t, find.byKey(const Key('submit')).last);
    await type(t, 'code', goodCode);
    await t.enterText(find.byKey(const Key('password')).last, 'Nouveau2026');
    await tap(t, find.byKey(const Key('submit')).last);
    expect(api.body('/auth/password/reset'), {'challengeId': 'c2', 'code': goodCode, 'password': 'Nouveau2026'});
    await wait(t, 3000);

    await tap(t, find.byKey(const Key('invitation')));
    await t.enterText(find.byKey(const Key('email')).last, 'karim@etap.com.tn');
    await type(t, 'code', goodCode);
    await t.enterText(find.byKey(const Key('password')).last, 'Karim2026');
    await tap(t, find.byKey(const Key('submit')).last);
    await wait(t, 3000);
    expect(find.text('karim@etap.com.tn'), findsOneWidget); // adresse déjà remplie pour se connecter
    await t.pump(const Duration(seconds: 31));
  });

  testWidgets('mon compte : nom, appareils, application d’authentification', (t) async {
    final api = FakeApi();
    final auth = await open(t, api, (a) => AccountScreen(auth: a..user = User.fromJson(meJson)));
    expect(find.text('Chrome · Windows'), findsOneWidget);
    await tap(t, find.byTooltip('Déconnecter'));
    await tap(t, find.byKey(const Key('confirm')));
    expect(api.closed, ['/auth/me/sessions/s2']);
    expect(find.text('Chrome · Windows'), findsNothing);

    await tap(t, find.text('Sami Ben Ali'));
    await type(t, 'name', 'Sami B. Ali');
    await tap(t, find.byKey(const Key('submit')));
    expect(auth.user!.fullName, 'Sami B. Ali');
    expect(find.text('Sami B. Ali'), findsOneWidget);

    await tap(t, find.text('Désactivée'));
    await type(t, 'current', 'Sami2026');
    await tap(t, find.byKey(const Key('submit')));
    expect(find.text('ABCD EFGH IJKL MNOP'), findsOneWidget);
    await type(t, 'code', goodCode);
    await wait(t);
    expect(find.textContaining('AAAAA-11111'), findsOneWidget);
    await tap(t, find.byKey(const Key('done')));
    expect(auth.user!.totpEnabled, isTrue);
    expect(find.text('Activée'), findsOneWidget);
  });

  test('réponses du serveur traduites, avec leur délai', () async {
    const locked = 'Connexion bloquée après 5 essais. Réessayez dans 12 min ou choisissez un nouveau mot de passe.';
    expect(trServer(locked), locked);
    unawaited(AppSettings.instance.setLang(AppLang.en));
    expect(trServer(locked), 'Too many tries. Try again in 12 min.');
    expect(trServer('Attendez 25 s avant de demander un autre code.'), 'Wait 25 s before asking for another code.');
    expect(trServer('Utilisez votre adresse professionnelle (@etap.com.tn).'), 'Use your work address (@etap.com.tn).');
    expect(trServer('Message inconnu'), 'Message inconnu');
  });

  test('règle du mot de passe', () {
    expect([passwordOk('Azerty12'), passwordOk('azertyui'), passwordOk('12345678'), passwordOk('Az1'), passwordOk('سلامة2026')], [true, false, false, false, true]);
  });
}
