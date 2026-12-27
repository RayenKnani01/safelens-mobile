import 'dart:async';
import '../../core/i18n.dart';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../auth/account_screen.dart';
import '../auth/auth_controller.dart';
import '../auth/user.dart';
import '../incidents/incident.dart';
import '../incidents/incident_detail_screen.dart';
import '../incidents/incidents_repository.dart';
import '../incidents/new_incident_screen.dart';
import '../incidents/outbox.dart';
import '../incidents/widgets/badges.dart';
import '../actions/actions_screen.dart';
import '../actions/corrective_action.dart';
import '../notifications/app_notification.dart';
import '../notifications/notifications_screen.dart';
import '../settings/settings_cards.dart';
import '../handovers/handovers_screen.dart';
import '../inspections/inspection.dart';
import '../inspections/inspections_screen.dart';
import '../permits/permit.dart';
import '../permits/permit_detail_screen.dart';
import '../permits/permits_screen.dart';
import '../ppe/ppe.dart';
import '../ppe/ppe_screen.dart';

/// Écran principal : accueil, actions, notifications, profil, avec le bouton « + » central.
/// Envoie aussi les rapports enregistrés hors ligne dès que le réseau revient.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.auth, required this.repository, this.outbox, this.syncEvery = const Duration(seconds: 45)});

  final AuthController auth;
  final IncidentsRepository repository;
  final Outbox? outbox;
  final Duration syncEvery;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _tab = 0;
  int _unread = 0;
  final _dashboard = GlobalKey<_DashboardState>();
  final _actionsKey = GlobalKey<ActionsScreenState>();
  final _notificationsKey = GlobalKey<NotificationsScreenState>();
  late final ActionsRepository _actions = ActionsRepository(widget.repository.api);
  late final NotificationsRepository _notifications = NotificationsRepository(widget.repository.api);
  late final Outbox _outbox = widget.outbox ?? Outbox(widget.repository);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sync();
    _timer = Timer.periodic(widget.syncEvery, (_) => _sync());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _sync();
  }

  /// Rapports en attente + nombre de notifications non lues.
  Future<void> _sync() async {
    final sent = await _outbox.flush().catchError((_) => <Incident>[]);
    if (sent.isNotEmpty) {
      _dashboard.currentState?.reload();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(sent.length == 1 ? tr('{0} envoyé (enregistré hors ligne)', [sent.first.reference]) : tr('{0} rapports hors ligne envoyés', [sent.length])),
        ));
      }
    }
    try {
      final r = await _notifications.list();
      if (mounted) setState(() => _unread = r.unread);
    } catch (_) {}
  }

  /// Ouvre l'incident ou l'action concernés par une notification.
  Future<void> _openNotification(AppNotification n) async {
    if (n.actionId != null && n.kind.startsWith('action_')) {
      try {
        final a = await _actions.get(n.actionId!);
        if (!mounted) return;
        await Navigator.push(context, MaterialPageRoute<bool>(builder: (_) => ActionDetailScreen(repository: _actions, action: a)));
        _actionsKey.currentState?.reload();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    } else if ((n.kind == 'inspection_assigned' || n.kind == 'inspection_reminder' || n.kind == 'inspection_overdue') && n.targetId != null) {
      final repo = InspectionsRepository(widget.repository.api);
      try {
        final i = await repo.get(n.targetId!);
        if (!mounted) return;
        await Navigator.push(context, MaterialPageRoute<bool>(builder: (_) => InspectionFormScreen(repository: repo, inspection: i)));
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    } else if (n.kind.startsWith('permit_') && n.targetId != null) {
      await Navigator.push(context,
          MaterialPageRoute<void>(builder: (_) => PermitDetailScreen(repository: PermitsRepository(widget.repository.api), permitId: n.targetId!)));
      _dashboard.currentState?.reload();
    } else if (n.kind.startsWith('ppe_')) {
      final manage = const {'ppe_requested', 'ppe_low_stock', 'ppe_check_due'}.contains(n.kind);
      await Navigator.push(context,
          MaterialPageRoute<void>(builder: (_) => PpeScreen(repository: PpeRepository(widget.repository.api), user: widget.auth.user, manage: manage)));
      _dashboard.currentState?.reload();
    } else if (n.kind == 'handover_posted') {
      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => HandoversScreen(repository: HandoversRepository(widget.repository.api))));
    } else if (n.incidentId != null) {
      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => IncidentDetailScreen(repository: widget.repository, incidentId: n.incidentId!)));
      _dashboard.currentState?.reload();
    }
  }

  /// Le formulaire s'ouvre depuis l'élément touché : bouton « + » ou carte violette.
  Future<void> _newReport(BuildContext from, {double radius = 26}) async {
    await openFrom<void>(from, (_) => NewIncidentScreen(repository: widget.repository, outbox: _outbox, mySites: widget.auth.user?.siteIds ?? const {}), radius: radius);
    _dashboard.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: switch (_tab) {
          0 => _Dashboard(
              key: _dashboard,
              auth: widget.auth,
              repository: widget.repository,
              outbox: _outbox,
              unread: _unread,
              onNew: _newReport,
              onBell: () => setState(() => _tab = 2),
            ),
          1 => ActionsScreen(key: _actionsKey, repository: _actions),
          2 => NotificationsScreen(
              key: _notificationsKey,
              repository: _notifications,
              onOpen: _openNotification,
              onUnreadChanged: (n) => setState(() => _unread = n),
            ),
          _ => _Profile(key: const ValueKey('profile'), auth: widget.auth, outbox: _outbox),
        },
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      floatingActionButton: Builder(
        builder: (from) => Pressable(
        onTap: () => _newReport(from, radius: 33),
        scale: 0.9,
        child: Container(
          key: const Key('new-report'),
          width: 66,
          height: 66,
          decoration: BoxDecoration(
            gradient: SafeLensGradients.brand,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 5),
            boxShadow: SafeLensShadows.glow(SafeLensColors.orange),
          ),
          child: const Icon(Icons.add_rounded, color: Colors.white, size: 32),
        ),
        ),
      ).animate().scale(delay: 300.ms, duration: 500.ms, curve: Curves.easeOutBack),
      bottomNavigationBar: _BottomBar(index: _tab, unread: _unread, onChanged: (i) => setState(() => _tab = i)),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.index, required this.onChanged, this.unread = 0});

  final int index;
  final int unread;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget tab(int i, IconData icon, IconData active, String label, {int badge = 0}) {
      final on = i == index;
      return Expanded(
        child: Pressable(
          onTap: () => onChanged(i),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Badge(
              isLabelVisible: badge > 0,
              label: Text(badge > 9 ? '9+' : '$badge'),
              backgroundColor: SafeLensColors.pink,
              child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              decoration: BoxDecoration(
                color: on ? SafeLensColors.softOrange : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: AnimatedScale(
                scale: on ? 1.12 : 1,
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOutBack,
                child: Icon(on ? active : icon, color: on ? SafeLensColors.orange : SafeLensColors.muted),
              ),
            ),
            ),
            const SizedBox(height: 4),
            Text(label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                  color: on ? SafeLensColors.orange : SafeLensColors.muted,
                )),
          ]),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [BoxShadow(color: SafeLensColors.ink.withValues(alpha: 0.1), blurRadius: 30, offset: const Offset(0, -4))],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 68,
          child: Row(children: [
            tab(0, Icons.home_outlined, Icons.home_rounded, tr('Accueil')),
            tab(1, Icons.assignment_turned_in_outlined, Icons.assignment_turned_in_rounded, tr('Actions')),
            const SizedBox(width: 76),
            tab(2, Icons.notifications_none_rounded, Icons.notifications_rounded, tr('Alertes'), badge: unread),
            tab(3, Icons.person_outline_rounded, Icons.person_rounded, tr('Profil')),
          ]),
        ),
      ),
    );
  }
}

enum _Filter { all, drafts, sent, toFix }

extension on _Filter {
  String get label => switch (this) {
        _Filter.all => tr('Tous'),
        _Filter.drafts => tr('Brouillons'),
        _Filter.sent => tr('Envoyés'),
        _Filter.toFix => tr('À corriger'),
      };

  bool keep(Incident i) => switch (this) {
        _Filter.all => true,
        _Filter.drafts => i.status == IncidentStatus.draft,
        _Filter.sent => i.status != IncidentStatus.draft && i.status != IncidentStatus.returned,
        _Filter.toFix => i.status == IncidentStatus.returned,
      };
}

class _Dashboard extends StatefulWidget {
  const _Dashboard({
    super.key,
    required this.auth,
    required this.repository,
    required this.outbox,
    required this.onNew,
    required this.onBell,
    this.unread = 0,
  });

  final AuthController auth;
  final IncidentsRepository repository;
  final Outbox outbox;
  final void Function(BuildContext from) onNew;
  final VoidCallback onBell;
  final int unread;

  @override
  State<_Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<_Dashboard> {
  List<Incident>? _items;
  String? _error;
  Map<String, String> _headers = const {};
  int _permitsTodo = 0;
  int _ppeTodo = 0;
  _Filter _filter = _Filter.all;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    try {
      final h = await widget.repository.api.authHeaders();
      final items = await widget.repository.mine();
      if (mounted) {
        setState(() {
          _headers = h;
          _items = items;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    try {
      final permits = await PermitsRepository(widget.repository.api).list();
      if (mounted) setState(() => _permitsTodo = permits.where((p) => p.todo != null).length);
    } catch (_) {} // hors ligne : la carte reste sans compteur
    try {
      final ppe = PpeRepository(widget.repository.api);
      final u = widget.auth.user;
      var n = (await ppe.mine()).where((i) => i.toConfirm).length;
      if (u?.role == Role.supervisor || u?.role == Role.hseManager) {
        final all = await ppe.overview();
        n += all.issues.where((i) => i.requested && managesPpe(u, i.siteId)).length + all.units.where((x) => x.overdue && managesPpe(u, x.siteId)).length;
      }
      if (mounted) setState(() => _ppeTodo = n);
    } catch (_) {}
  }

  Future<void> _open(Incident i) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => IncidentDetailScreen(repository: widget.repository, incidentId: i.id, preview: i, headers: _headers)),
    );
    reload();
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.auth.user;
    final items = _items;
    final now = DateTime.now();
    final thisMonth = items?.where((i) => i.occurredAt.year == now.year && i.occurredAt.month == now.month).length;
    final toFix = items?.where((i) => i.status == IncidentStatus.returned).length;
    final closed = items?.where((i) => i.status == IncidentStatus.closed).length;
    final shown = items?.where(_filter.keep).toList();

    return RefreshIndicator(
      onRefresh: reload,
      color: SafeLensColors.orange,
      edgeOffset: 40,
      child: CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: Stack(clipBehavior: Clip.none, children: [
            SizedBox(
              height: 230,
              child: GradientHeader(
                photo: Photos.pumpjack,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        _Avatar(name: user?.fullName ?? '?'),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(tr('Bonjour,'), style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 14)),
                            Text(user?.fullName ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
                          ]),
                        ),
                        Pressable(
                          onTap: widget.onBell,
                          child: _GlassButton(key: const Key('bell'), icon: Icons.notifications_none_rounded, count: widget.unread),
                        ),
                      ]),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(999)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.badge_outlined, color: Colors.white, size: 15),
                          const SizedBox(width: 6),
                          Text(user?.role.label ?? '', style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600)),
                        ]),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              top: 168,
              child: Row(children: [
                _Stat(order: 0, value: thisMonth, label: tr('Ce mois'), icon: Icons.description_outlined, color: SafeLensColors.violet, soft: SafeLensColors.softViolet),
                const SizedBox(width: 10),
                _Stat(order: 1, value: toFix, label: tr('À corriger'), icon: Icons.assignment_return_outlined, color: SafeLensColors.amber, soft: SafeLensColors.softAmber),
                const SizedBox(width: 10),
                _Stat(order: 2, value: closed, label: tr('Clôturés'), icon: Icons.task_alt_rounded, color: SafeLensColors.teal, soft: SafeLensColors.softTeal),
              ]),
            ),
          ]),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 100)),
        SliverToBoxAdapter(child: _OutboxBanner(outbox: widget.outbox, onSent: reload)),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: Builder(
              builder: (from) => Pressable(
              onTap: () => widget.onNew(from),
              scale: 0.98,
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: SafeLensGradients.ai,
                  borderRadius: BorderRadius.circular(26),
                  boxShadow: SafeLensShadows.glow(SafeLensColors.violet),
                ),
                child: Row(children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(18)),
                    child: const Icon(Icons.auto_awesome, color: Colors.white, size: 26),
                  ).animate(onPlay: (c) => c.repeat()).shimmer(delay: 1800.ms, duration: 1200.ms, color: Colors.white54),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('Nouveau signalement'), style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(tr('Photo + voix : l’IA rédige pour vous'), style: const TextStyle(color: Colors.white, fontSize: 12.5)),
                    ]),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: Colors.white),
                ]),
              ),
              ),
            ).animate().fadeIn(delay: 250.ms).slideY(begin: 0.2),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          sliver: SliverToBoxAdapter(
            child: Row(children: [
              Expanded(
                child: _Tile(
                  key: const Key('tile-inspections'),
                  icon: Icons.checklist_rounded,
                  color: SafeLensColors.teal,
                  label: tr('Inspections'),
                  onTap: (from) => openFrom<void>(
                      from, (_) => InspectionsScreen(repository: InspectionsRepository(widget.repository.api))),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _Tile(
                  key: const Key('tile-handover'),
                  icon: Icons.record_voice_over_rounded,
                  color: SafeLensColors.violet,
                  label: tr('Passation'),
                  onTap: (from) => openFrom<void>(
                      from, (_) => HandoversScreen(repository: HandoversRepository(widget.repository.api))),
                ),
              ),
            ]).animate().fadeIn(delay: 320.ms),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          sliver: SliverToBoxAdapter(
            child: Row(children: [
              Expanded(
                child: _Tile(
                  key: const Key('tile-permits'),
                  icon: Icons.assignment_rounded,
                  color: SafeLensColors.orange,
                  label: tr('Permis'),
                  todo: _permitsTodo,
                  onTap: (from) async {
                    await openFrom<void>(
                        from, (_) => PermitsScreen(repository: PermitsRepository(widget.repository.api), mySites: user?.siteIds ?? const {}));
                    reload();
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _Tile(
                  key: const Key('tile-ppe'),
                  icon: Icons.health_and_safety_rounded,
                  color: SafeLensColors.sky,
                  label: tr('EPI'),
                  todo: _ppeTodo,
                  onTap: (from) async {
                    await openFrom<void>(from, (_) => PpeScreen(repository: PpeRepository(widget.repository.api), user: user));
                    reload();
                  },
                ),
              ),
            ]).animate().fadeIn(delay: 380.ms),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 26, 20, 10),
          sliver: SliverToBoxAdapter(child: SectionTitle(tr('Mes signalements'), action: items == null ? null : tr('{0} au total', [items.length]))),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                for (final f in _Filter.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Pressable(
                      onTap: () => setState(() => _filter = f),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        decoration: BoxDecoration(
                          color: f == _filter ? SafeLensColors.ink : Colors.white,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: f == _filter ? SafeLensColors.ink : SafeLensColors.line),
                        ),
                        child: Text(f.label,
                            style: TextStyle(
                              color: f == _filter ? Colors.white : SafeLensColors.muted,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            )),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 12)),
        if (_error != null)
          SliverToBoxAdapter(
              child: EmptyState(icon: Icons.wifi_off_rounded, text: _error!, photo: Photos.platform, action: tr('Réessayer'), onAction: reload))
        else if (shown == null)
          const SliverToBoxAdapter(child: SkeletonList(height: 98))
        else if (shown.isEmpty)
          SliverToBoxAdapter(
            child: EmptyState(
              icon: Icons.inbox_outlined,
              text: _filter == _Filter.all ? tr('Aucun signalement pour l’instant.\nAppuyez sur « + » pour en créer un.') : tr('Rien dans cette catégorie.'),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
            sliver: SliverList.separated(
              itemCount: shown.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (_, n) => _ReportCard(
                incident: shown[n],
                imageUrl: shown[n].photos.isEmpty ? null : widget.repository.api.absolute(shown[n].photos.first.url),
                headers: _headers,
                onTap: () => _open(shown[n]),
              ).animate(delay: (60 * n.clamp(0, 8)).ms).fadeIn(duration: 350.ms).slideY(begin: 0.15, curve: Curves.easeOutCubic),
            ),
          ),
      ]),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final initials = name.trim().split(RegExp(r'\s+')).take(2).map((w) => w.isEmpty ? '' : w[0].toUpperCase()).join();
    return Container(
      width: 48,
      height: 48,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withValues(alpha: 0.6), width: 3),
      ),
      child: ShaderMask(
        shaderCallback: (r) => SafeLensGradients.hero.createShader(r),
        child: Text(initials, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17)),
      ),
    );
  }
}

/// Rapports enregistrés hors ligne, en attente d'envoi.
class _OutboxBanner extends StatelessWidget {
  const _OutboxBanner({required this.outbox, required this.onSent});

  final Outbox outbox;
  final VoidCallback onSent;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: outbox,
        builder: (context, _) {
          final n = outbox.pending;
          if (n == 0) return const SizedBox.shrink();
          final refused = outbox.entries.where((e) => e.lastError != null).toList();
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Container(
              key: const Key('outbox-banner'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: SafeLensColors.softSky,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: SafeLensColors.sky.withValues(alpha: 0.4)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Icon(Icons.cloud_upload_outlined, color: SafeLensColors.sky),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(tr('{0} rapport{1} en attente d’envoi', [n, n > 1 ? 's' : '']),
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                  outbox.flushing
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
                      : TextButton(
                          onPressed: () async {
                            final sent = await outbox.flush();
                            if (sent.isNotEmpty) onSent();
                            if (context.mounted && outbox.pending > 0 && sent.isEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(tr('Toujours pas de réseau : nouvel essai automatique.'))));
                            }
                          },
                          child: Text(tr('Envoyer')),
                        ),
                ]),
                Text(tr('Enregistrés sans réseau : ils partent automatiquement dès que la connexion revient.'),
                    style: const TextStyle(color: SafeLensColors.muted, fontSize: 12.5)),
                for (final e in refused) ...[
                  const SizedBox(height: 6),
                  Text(tr('« {0} » refusé : {1}', [e.draft.title.isEmpty ? 'Sans titre' : e.draft.title, e.lastError]),
                      style: const TextStyle(color: SafeLensColors.red, fontSize: 12.5)),
                ],
              ]),
            ),
          );
        },
      );
}

class _GlassButton extends StatelessWidget {
  const _GlassButton({super.key, required this.icon, this.count = 0});

  final IconData icon;
  final int count;

  @override
  Widget build(BuildContext context) => Stack(clipBehavior: Clip.none, children: [
        Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(16)),
          child: Icon(icon, color: Colors.white, size: 22),
        ),
        if (count > 0)
          Positioned(
            right: -4,
            top: -4,
            child: Container(
              constraints: const BoxConstraints(minWidth: 20),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: SafeLensColors.amber,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: Text(count > 9 ? '9+' : '$count',
                  textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
            ).animate(onPlay: (c) => c.repeat(reverse: true)).scaleXY(end: 1.12, duration: 700.ms),
          ),
      ]);
}

class _Stat extends StatelessWidget {
  const _Stat({required this.order, required this.value, required this.label, required this.icon, required this.color, required this.soft});

  final int order;
  final int? value;
  final String label;
  final IconData icon;
  final Color color;
  final Color soft;

  @override
  Widget build(BuildContext context) => Expanded(
        child: AppCard(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SoftIcon(icon, color: color, background: soft),
            const SizedBox(height: 10),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: (value ?? 0).toDouble()),
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              builder: (_, v, __) => Text(value == null ? '–' : '${v.round()}',
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, height: 1.1)),
            ),
            Text(label, style: const TextStyle(color: SafeLensColors.muted, fontSize: 12, fontWeight: FontWeight.w500)),
          ]),
          // Expanded doit rester l'enfant direct du Row : c'est la carte qu'on anime.
        ).animate(delay: (80 * order).ms).fadeIn(duration: 400.ms).slideY(begin: 0.4, curve: Curves.easeOutCubic),
      );
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({required this.incident, required this.imageUrl, required this.headers, required this.onTap});

  final Incident incident;
  final String? imageUrl;
  final Map<String, String> headers;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final i = incident;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
      child: Row(children: [
        Hero(
          tag: 'incident-photo-${i.id}',
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(width: 72, height: 72, child: _Thumb(url: imageUrl, headers: headers, incident: i)),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(i.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(height: 4),
            Text('${i.reference} · ${formatDateTime(i.occurredAt)}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: SafeLensColors.muted, fontSize: 12)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [StatusChip(i.status), SeverityChip(i.severity)]),
          ]),
        ),
        const Icon(Icons.chevron_right_rounded, color: SafeLensColors.muted),
      ]),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.url, required this.headers, required this.incident});

  final String? url;
  final Map<String, String> headers;
  final Incident incident;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [incident.severity.softColor, incident.severity.color.withValues(alpha: 0.35)]),
      ),
      child: Icon(incident.type.icon, color: incident.severity.color, size: 30),
    );
    if (url == null) return fallback;
    return Image.network(url!, headers: headers, fit: BoxFit.cover, errorBuilder: (_, __, ___) => fallback);
  }
}

class _Profile extends StatelessWidget {
  const _Profile({super.key, required this.auth, required this.outbox});

  final AuthController auth;
  final Outbox outbox;

  @override
  Widget build(BuildContext context) {
    final u = auth.user;
    return ListView(padding: EdgeInsets.zero, children: [
      SizedBox(
        height: 260,
        child: GradientHeader(
          photo: Photos.dunes,
          child: SafeArea(
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                _Avatar(name: u?.fullName ?? '?').animate().scale(curve: Curves.easeOutBack, duration: 500.ms),
                const SizedBox(height: 12),
                Text(u?.fullName ?? '', style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
                Text(u?.email ?? '', style: TextStyle(color: Colors.white.withValues(alpha: 0.85))),
              ]),
            ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          AppCard(
            child: Row(children: [
              const SoftIcon(Icons.badge_outlined, color: SafeLensColors.violet, background: SafeLensColors.softViolet),
              const SizedBox(width: 12),
              Expanded(child: Text(tr('Rôle'), style: const TextStyle(color: SafeLensColors.muted))),
              Text(u?.role.label ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
          ),
          const SizedBox(height: 12),
          AppCard(
            key: const Key('account'),
            onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => AccountScreen(auth: auth))),
            child: Row(children: [
              const SoftIcon(Icons.manage_accounts_outlined, color: SafeLensColors.orange, background: SafeLensColors.softOrange),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('Mon compte'), style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(tr('Nom, mot de passe, appareils connectés'), style: const TextStyle(color: SafeLensColors.muted, fontSize: 13)),
                ]),
              ),
              const Icon(Icons.chevron_right_rounded, color: SafeLensColors.muted),
            ]),
          ),
          const SizedBox(height: 12),
          SettingsCards(onLanguage: (l) => auth.account.setLanguage(l.name).catchError((_) {})),
          const SizedBox(height: 12),
          AppCard(
            onTap: () async {
              // Des rapports hors ligne seraient perdus : on prévient avant de se déconnecter.
              if (outbox.pending > 0) {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(tr('Rapports non envoyés')),
                    content: Text(tr('{0} rapport(s) attendent le réseau. Ils seront envoyés à votre prochaine connexion sur ce téléphone.', [outbox.pending])),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Annuler'))),
                      TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Se déconnecter'))),
                    ],
                  ),
                );
                if (ok != true) return;
              }
              auth.logout();
            },
            child: Row(children: [
              const SoftIcon(Icons.logout_rounded, color: SafeLensColors.red, background: SafeLensColors.softRed),
              const SizedBox(width: 12),
              Expanded(child: Text(tr('Se déconnecter'), style: const TextStyle(fontWeight: FontWeight.w700, color: SafeLensColors.red))),
            ]),
          ),
        ].animate(interval: 80.ms).fadeIn().slideY(begin: 0.2)),
      ),
    ]);
  }
}

class _Tile extends StatelessWidget {
  const _Tile({super.key, required this.icon, required this.color, required this.label, required this.onTap, this.todo = 0});
  final IconData icon;
  final Color color;
  final String label;

  /// Nombre de choses qui attendent, affiché à droite.
  final int todo;
  final void Function(BuildContext from) onTap;

  @override
  Widget build(BuildContext context) => AppCard(
        onTap: () => onTap(context),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Row(children: [
          SoftIcon(icon, color: color, background: color.withValues(alpha: 0.12), size: 22),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700))),
          if (todo > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(color: SafeLensColors.softOrange, borderRadius: BorderRadius.circular(999)),
              child: Text('$todo', semanticsLabel: tr('{0} à faire', [todo]), style: TextStyle(color: SafeLensColors.readable(SafeLensColors.orange, on: SafeLensColors.softOrange), fontWeight: FontWeight.w800, fontSize: 12.5)),
            ),
        ]),
      );
}
