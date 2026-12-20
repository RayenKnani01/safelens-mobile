import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../auth/auth_controller.dart';
import '../auth/user.dart';

/// Accueil terrain. La capture d'incident arrive au Sprint 3.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.auth});

  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    final user = auth.user;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: SafeLensColors.navy,
        foregroundColor: Colors.white,
        title: const Text('SafeLens'),
        actions: [
          IconButton(
            tooltip: 'Déconnexion',
            icon: const Icon(Icons.logout),
            onPressed: auth.logout,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('Bonjour, ${user?.firstName ?? ''}',
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          if (user != null) Text(user.role.label, style: const TextStyle(color: SafeLensColors.orange, fontWeight: FontWeight.w600)),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: () => ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text('Signalement : disponible au Sprint 3'))),
            icon: const Icon(Icons.add_a_photo_outlined),
            label: const Text('Nouveau signalement', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(height: 16),
          const Card(
            child: ListTile(
              leading: Icon(Icons.inbox_outlined),
              title: Text('Mes signalements'),
              subtitle: Text('Aucun signalement pour le moment'),
            ),
          ),
        ],
      ),
    );
  }
}
