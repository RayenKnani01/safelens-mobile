import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/i18n.dart';
import 'core/api_client.dart';
import 'core/brand.dart';
import 'core/glass.dart';
import 'core/motion.dart';
import 'core/offline_cache.dart';
import 'core/server_address.dart';
import 'core/theme.dart';
import 'core/token_storage.dart';
import 'features/auth/auth_controller.dart';
import 'features/auth/login_screen.dart';
import 'features/auth/onboarding_screen.dart';
import 'features/home/home_screen.dart';
import 'features/incidents/incidents_repository.dart';
import 'features/incidents/outbox.dart';
import 'features/offline/voice_packs.dart';

Future<void> main() async {
  // Doit précéder tout appel à un plugin (stockage sécurisé, etc.).
  WidgetsFlutterBinding.ensureInitialized();
  await AppSettings.instance.load();
  final api = ApiClient(tokens: TokenStorage());
  await ServerAddress().apply(api);
  await OfflineCache.instance.open();
  await VoicePacks.instance.open();
  final auth = AuthController(api)..restore();
  final repository = IncidentsRepository(api);
  runApp(SafeLensApp(auth: auth, repository: repository, outbox: Outbox(repository)));
}

class SafeLensApp extends StatefulWidget {
  const SafeLensApp({super.key, required this.auth, required this.repository, this.outbox});

  final AuthController auth;
  final IncidentsRepository repository;
  final Outbox? outbox;

  @override
  State<SafeLensApp> createState() => _SafeLensAppState();
}

class _SafeLensAppState extends State<SafeLensApp> with WidgetsBindingObserver {
  final _settings = AppSettings.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _settings.addListener(_refresh);
    SafeLensColors.dark = _dark;
    Transparency.refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _settings.removeListener(_refresh);
    super.dispose();
  }

  bool get _dark => switch (_settings.look) {
        AppLook.light => false,
        AppLook.dark => true,
        AppLook.system => WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark,
      };

  /// Le téléphone passe en mode sombre (réglage, ou coucher du soleil).
  @override
  void didChangePlatformBrightness() => _refresh();

  /// « Réduire les animations » change pendant que l'application est ouverte.
  @override
  void didChangeAccessibilityFeatures() => mounted ? setState(() {}) : null;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) Transparency.refresh();
  }

  void _refresh() {
    if (!mounted) return;
    final dark = _dark;
    if (dark != SafeLensColors.dark) {
      SafeLensColors.dark = dark;
      // Les couleurs ne viennent pas d'un widget hérité : on redessine tout, sans perdre ni écran ni saisie.
      void redraw(Element e) {
        e.markNeedsBuild();
        e.visitChildren(redraw);
      }

      (context as Element).visitChildren(redraw);
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'DerrickSafe',
        debugShowCheckedModeBanner: false,
        theme: SafeLensTheme.forField(gloves: _settings.gloves),
        locale: _settings.lang.locale,
        supportedLocales: AppLang.values.map((l) => l.locale).toList(),
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, child) => MediaQuery(
          // Un seul réglage pour tous les écrans, celui de l'iPhone compris.
          data: MediaQuery.of(context).copyWith(textScaler: _scale(context), disableAnimations: Motion.reduced(context)),
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: SafeLensTheme.statusBar,
            // Toucher à côté d'un champ ferme le clavier : le pavé numérique de l'iPhone n'a pas de touche « OK ».
            child: GestureDetector(onTap: () => FocusManager.instance.primaryFocus?.unfocus(), child: child!),
          ),
        ),
        home: ListenableBuilder(
          key: ValueKey(_settings.lang), // la langue change : tous les écrans se reconstruisent
          listenable: widget.auth,
          builder: (context, _) => switch (widget.auth.status) {
            AuthStatus.unknown => const _Splash(),
            AuthStatus.authenticated => HomeScreen(auth: widget.auth, repository: widget.repository, outbox: widget.outbox),
            AuthStatus.unauthenticated => _SignedOut(auth: widget.auth),
          },
        ),
      );

  /// Mode gants : textes 15 % plus grands. L'iPhone suit aussi « Taille du texte » des réglages, dans une limite
  /// que les écrans supportent.
  TextScaler _scale(BuildContext context) {
    final gloves = _settings.gloves ? 1.15 : 1.0;
    if (!isIos) return TextScaler.linear(gloves);
    final system = MediaQuery.textScalerOf(context).scale(16) / 16;
    return TextScaler.linear((system * gloves).clamp(0.9, 1.25));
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
              tween: Tween(begin: Motion.still ? 1 : 0.85, end: 1),
              duration: const Duration(milliseconds: 500),
              curve: Curves.easeOutCubic,
              builder: (_, v, child) => Transform.scale(scale: v, child: child),
              child: const BrandSymbol(size: 132),
            ),
          ),
        ),
      );
}
