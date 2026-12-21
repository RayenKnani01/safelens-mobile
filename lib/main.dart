import 'package:flutter/material.dart';

import 'core/api_client.dart';
import 'core/theme.dart';
import 'core/token_storage.dart';
import 'features/auth/auth_controller.dart';
import 'features/auth/login_screen.dart';
import 'features/auth/onboarding_screen.dart';
import 'features/home/home_screen.dart';
import 'features/incidents/incidents_repository.dart';
import 'features/incidents/outbox.dart';

void main() {
  // Doit précéder tout appel à un plugin (stockage sécurisé, etc.).
  WidgetsFlutterBinding.ensureInitialized();
  final api = ApiClient(tokens: TokenStorage());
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
    return MaterialApp(
      title: 'SafeLens',
      debugShowCheckedModeBanner: false,
      theme: SafeLensTheme.light,
      home: ListenableBuilder(
        listenable: auth,
        builder: (context, _) => switch (auth.status) {
          AuthStatus.unknown => const _Splash(),
          AuthStatus.authenticated => HomeScreen(auth: auth, repository: repository, outbox: outbox),
          AuthStatus.unauthenticated => _SignedOut(auth: auth),
        },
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

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: DecoratedBox(
          decoration: BoxDecoration(gradient: SafeLensGradients.hero),
          child: Center(child: Icon(Icons.verified_user_rounded, color: Colors.white, size: 72)),
        ),
      );
}
