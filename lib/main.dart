import 'package:flutter/material.dart';

import 'core/api_client.dart';
import 'core/theme.dart';
import 'core/token_storage.dart';
import 'features/auth/auth_controller.dart';
import 'features/auth/login_screen.dart';
import 'features/home/home_screen.dart';
import 'features/incidents/incidents_repository.dart';

void main() {
  // Doit précéder tout appel à un plugin (stockage sécurisé, etc.).
  WidgetsFlutterBinding.ensureInitialized();
  final api = ApiClient(tokens: TokenStorage());
  final auth = AuthController(api)..restore();
  runApp(SafeLensApp(auth: auth, repository: IncidentsRepository(api)));
}

class SafeLensApp extends StatelessWidget {
  const SafeLensApp({super.key, required this.auth, required this.repository});

  final AuthController auth;
  final IncidentsRepository repository;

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
          AuthStatus.authenticated => HomeScreen(auth: auth, repository: repository),
          AuthStatus.unauthenticated => LoginScreen(auth: auth),
        },
      ),
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) => const Scaffold(
        backgroundColor: SafeLensColors.navy,
        body: Center(child: CircularProgressIndicator(color: SafeLensColors.orange)),
      );
}
