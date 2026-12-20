import 'package:flutter/material.dart';

import 'core/api_client.dart';
import 'core/theme.dart';
import 'core/token_storage.dart';
import 'features/auth/auth_controller.dart';
import 'features/auth/login_screen.dart';
import 'features/home/home_screen.dart';

void main() {
  final auth = AuthController(ApiClient(tokens: TokenStorage()))..restore();
  runApp(SafeLensApp(auth: auth));
}

class SafeLensApp extends StatelessWidget {
  const SafeLensApp({super.key, required this.auth});

  final AuthController auth;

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
          AuthStatus.authenticated => HomeScreen(auth: auth),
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
