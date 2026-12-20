import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../auth/auth_controller.dart';
import '../auth/user.dart';
import '../incidents/incident.dart';
import '../incidents/incident_detail_screen.dart';
import '../incidents/incidents_repository.dart';
import '../incidents/new_incident_screen.dart';
import '../incidents/widgets/badges.dart';

/// Accueil terrain : mes signalements + bouton « Signaler ».
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.auth, required this.repository});

  final AuthController auth;
  final IncidentsRepository repository;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Incident>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await widget.repository.mine();
      if (mounted) {
        setState(() {
          _items = items;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _open(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.auth.user;
    final items = _items;
    final toFix = items?.where((i) => i.status == IncidentStatus.returned).length ?? 0;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: SafeLensColors.navy,
        foregroundColor: Colors.white,
        title: const Text('SafeLens'),
        actions: [IconButton(tooltip: 'Déconnexion', icon: const Icon(Icons.logout), onPressed: widget.auth.logout)],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('new-report'),
        backgroundColor: SafeLensColors.orange,
        foregroundColor: Colors.white,
        onPressed: () => _open(NewIncidentScreen(repository: widget.repository)),
        icon: const Icon(Icons.add_a_photo_outlined),
        label: const Text('Signaler', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 100), children: [
          Text('Bonjour, ${user?.firstName ?? ''}', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
          if (user != null) Text(user.role.label, style: const TextStyle(color: SafeLensColors.orange, fontWeight: FontWeight.w600)),
          if (toFix > 0) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFFEF3F2), borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                const Icon(Icons.assignment_return_outlined, color: SafeLensColors.critical),
                const SizedBox(width: 10),
                Expanded(child: Text('$toFix signalement${toFix > 1 ? 's' : ''} à corriger',
                    style: const TextStyle(color: SafeLensColors.critical, fontWeight: FontWeight.w600))),
              ]),
            ),
          ],
          const SizedBox(height: 20),
          const Text('Mes signalements', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          if (_error != null)
            Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: Text(_error!, textAlign: TextAlign.center))
          else if (items == null)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Text('Aucun signalement. Appuyez sur « Signaler » pour en créer un.',
                  textAlign: TextAlign.center, style: TextStyle(color: SafeLensColors.muted)),
            )
          else
            for (final i in items)
              Card(
                elevation: 0,
                color: Colors.white,
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Color(0xFFE3E8EF))),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  leading: CircleAvatar(
                    backgroundColor: i.severity.color.withValues(alpha: 0.12),
                    child: Icon(i.type.icon, color: i.severity.color),
                  ),
                  title: Text(i.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(children: [
                      StatusChip(i.status),
                      const SizedBox(width: 8),
                      Flexible(child: Text('${i.reference} · ${formatDateTime(i.occurredAt)}',
                          overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
                    ]),
                  ),
                  onTap: () => _open(IncidentDetailScreen(repository: widget.repository, incidentId: i.id)),
                ),
              ),
        ]),
      ),
    );
  }
}
