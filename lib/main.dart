import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/i18n.dart';
import 'core/api_client.dart';
import 'core/motion.dart';
import 'core/server_address.dart';
import 'core/theme.dart';
import 'core/token_storage.dart';
import 'features/auth/auth_controller.dart';
import 'features/auth/login_screen.dart';
import 'features/auth/onboarding_screen.dart';
import 'features/home/home_screen.dart';
import 'features/incidents/incidents_repository.dart';
import 'features/incidents/outbox.dart';

Future<void> main() async {
  // Doit précéder tout appel à un plugin (stockage sécurisé, etc.).
  WidgetsFlutterBinding.ensureInitialized();
  await AppSettings.instance.load();
  final api = ApiClient(tokens: TokenStorage());
  await ServerAddress().apply(api);
  final auth = AuthController(api)..restore();
  final repository = IncidentsRepository(api);
  runApp(SafeLensApp(auth: auth, repository: repository, outbox: Outbox(repository)));
}

class SafeLensApp extends StatelessWidget {
  const SafeLensApp({super.key, required this.auth, required this.repository, this.outbox});

  final AuthController auth;
  final IncidentsRepository repository;
  final Outbox? outbox;

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings.instance;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => MaterialApp(
        title: 'SafeLens',
        debugShowCheckedModeBanner: false,
        theme: SafeLensTheme.forField(gloves: settings.gloves),
        locale: settings.lang.locale,
        supportedLocales: AppLang.values.map((l) => l.locale).toList(),
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        // Mode gants : textes 15 % plus grands (les zones tactiles grandissent avec le thème).
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(settings.gloves ? 1.15 : 1)),
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle.dark,
            // Toucher à côté d'un champ ferme le clavier : le pavé numérique de l'iPhone n'a pas de touche « OK ».
            child: GestureDetector(onTap: () => FocusManager.instance.primaryFocus?.unfocus(), child: child!),
          ),
        ),
        home: ListenableBuilder(
          key: ValueKey(settings.lang), // la langue change : tous les écrans se reconstruisent
          listenable: auth,
          builder: (context, _) => switch (auth.status) {
            AuthStatus.unknown => const _Splash(),
            AuthStatus.authenticated => HomeScreen(auth: auth, repository: repository, outbox: outbox),
            AuthStatus.unauthenticated => _SignedOut(auth: auth),
          },
        ),
      ),
    );
  }
}

/// Présentation (une seule fois), puis connexion.
class _SignedOut extends StatefulWidget {
  const _SignedOut({required this.auth});

  final AuthController auth;

  @override
  State<_SignedOut> createState() => _SignedOutState();
}

class _SignedOutState extends State<_SignedOut> {
  final _prefs = OnboardingPrefs();
  bool? _seen;

  @override
  void initState() {
    super.initState();
    _prefs.seen().then((v) => mounted ? setState(() => _seen = v) : null);
  }

  void _done() {
    _prefs.markSeen();
    setState(() => _seen = true);
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 450),
        child: switch (_seen) {
          null => const _Splash(),
          false => OnboardingScreen(onDone: _done),
          true => LoginScreen(auth: widget.auth),
        },
      );
}

class _Splash extends StatefulWidget {
  const _Splash();

  @override
  State<_Splash> createState() => _SplashState();
}

class _SplashState extends State<_Splash> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Les photos des premiers écrans sont prêtes avant de les afficher.
    for (final p in const [Photos.platform, Photos.pumpjack, Photos.tallPumpjack]) {
      precacheImage(AssetImage(p), context, onError: (_, __) {});
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: DecoratedBox(
          decoration: const BoxDecoration(gradient: SafeLensGradients.hero),
          child: Center(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.7, end: 1),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutBack,
              builder: (_, v, child) => Transform.scale(scale: v, child: child),
              child: const Icon(Icons.verified_user_rounded, color: Colors.white, size: 72),
            ),
          ),
        ),
      );
}
