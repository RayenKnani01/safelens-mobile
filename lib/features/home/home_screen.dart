import 'dart:async';
import '../../core/i18n.dart';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import '../../core/animate.dart';
import '../../core/adaptive.dart';
import '../../core/avatar.dart';
import '../../core/device.dart';
import '../../core/glass.dart';
import '../../core/icons.dart';
import '../../core/lens_row.dart';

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
import '../incidents/review.dart';
import '../incidents/widgets/badges.dart';
import '../actions/actions_screen.dart';
import '../actions/corrective_action.dart';
import '../emergency/auto_evacuation_screen.dart';
import '../emergency/emergency.dart';
import '../emergency/emergency_screen.dart';
import '../emergency/sos_screen.dart';
import '../notifications/app_notification.dart';
import '../notifications/notifications_screen.dart';
import '../notifications/phone_alerts.dart';
import '../settings/settings_cards.dart';
import '../handovers/handovers_screen.dart';
import '../inspections/inspection.dart';
import '../inspections/inspections_screen.dart';
import '../permits/permit.dart';
import '../permits/permit_detail_screen.dart';
import '../permits/permits_screen.dart';
import '../ppe/ppe.dart';
import '../ppe/ppe_screen.dart';
import '../sites/site_board.dart';
import '../sites/site_screen.dart';
import '../weather/weather.dart';
import '../weather/weather_screen.dart';
import '../weather/weather_widgets.dart';

/// Écran principal : accueil, actions, notifications, profil, avec le bouton « + » central.
/// Envoie aussi les rapports enregistrés hors ligne dès que le réseau revient.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.auth, required this.repository, this.outbox, this.syncEvery = const Duration(seconds: 20)});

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
  late final EmergencyCenter _emergencies = EmergencyCenter(EmergencyRepository(widget.repository.api));
  final _shown = <String>{}; // alertes déjà affichées d'elles-mêmes
  Timer? _timer, _emergencyTimer;
  final _watcher = AlertWatcher();
  final _banners = <String, AppNotification>{}; // ce que disait chaque bannière, pour l'ouvrir sans attendre le réseau
  String? _emergencyOpen;

  /// iPhone : l'utilisateur descend dans une liste, la barre d'onglets se replie.
  bool _reading = false;

  void _show(int tab) => setState(() {
        _tab = tab;
        _reading = false;
      });

  ScrollDirection _heading = ScrollDirection.idle;

  /// Repli en descendant, retour dès qu'on remonte ou en haut de la page. Jamais avec des gants : la cible serait trop petite.
  bool _onScroll(ScrollNotification n) {
    if (!isIos || n.metrics.axis != Axis.vertical || AppSettings.instance.gloves) return false;
    if (n is UserScrollNotification) _heading = n.direction;
    final reading = switch (_heading) {
      ScrollDirection.reverse => n.metrics.extentBefore > 40 && (_reading || n.metrics.extentAfter > 40),
      ScrollDirection.forward => false,
      ScrollDirection.idle => _reading && n.metrics.extentBefore > 40,
    };
    if (reading != _reading) setState(() => _reading = reading);
    return false;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Device.alertsAllowed();
    Device.listen(alertTapped: _alertTapped, sync: () async {
      await _sync();
      return _outbox.pending == 0;
    });
    widget.repository.api.online.addListener(_onNetwork);
    widget.repository.api.live
      ..listen(_onLive)
      ..start();
    _sync();
    _timer = Timer.periodic(widget.syncEvery, (_) => _sync());
    _emergencies
      ..addListener(_onEmergency)
      ..restore().then((_) => _emergencies.refresh());
    // Les plans de mes sites sont mis de côté : une urgence coupe souvent le réseau.
    unawaited(SiteBoardRepository(widget.repository.api).keep(widget.auth.user?.siteIds ?? const {}));
    _emergencyTimer = Timer.periodic(widget.syncEvery ~/ 4, (_) => _emergencies.refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _emergencyTimer?.cancel();
    _emergencies.dispose();
    Device.stopListening();
    Device.badge(0); // déconnecté : plus rien à annoncer
    widget.repository.api.online.removeListener(_onNetwork);
    widget.repository.api.live
      ..unlisten(_onLive)
      ..stop();
    _reloadSoon?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      Device.clearAlerts();
      _sync();
      _emergencies.refresh();
      widget.repository.api.live.refresh();
      _checkEvacuation();
    } else if (state == AppLifecycleState.paused) {
      // Sans réponse (hors ligne), le serveur reprend les alertes de lui-même au bout de 45 secondes.
      _notifications.away().ignore();
      if (_outbox.pending > 0) Device.syncLater();
    }
  }

  /// Bannière touchée : ce dont elle parle s'ouvre, par-dessus l'onglet Alertes.
  Future<void> _alertTapped(String? id) async {
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    final report = id == 'outbox'; // « Rapport envoyé » : il est dans la liste de l'accueil
    _show(report ? 0 : 2);
    if (report) return;
    var n = _banners[id];
    if (n == null) {
      try {
        n = (await _notifications.list()).items.where((x) => x.id == id).firstOrNull;
      } catch (_) {} // hors ligne : la liste, ou l'alerte d'urgence déjà connue
      if (!mounted) return;
    }
    if (n != null) _notifications.read(n.id).then((_) => _notificationsKey.currentState?.reload()).ignore();
    final e = _emergencies.active.firstOrNull;
    if (n != null) {
      await _openNotification(n);
    } else if (e != null) {
      await _openEmergency(e.id, preview: e);
    }
  }

  /// Le même nombre dans l'application et sur l'icône de l'iPhone.
  void _setUnread(int n) {
    if (!mounted) return;
    setState(() => _unread = n);
    Device.badge(n);
  }

  /// Un SOS déjà vu qui devient une évacuation, ou des issues qui changent : l'alarme sonne de nouveau.
  String _alarmKey(Emergency e) => '${e.id} ${[for (final a in e.avoid) a.at].join()}';
  bool _rings(Emergency e) => e.ringsFor(widget.auth.user?.id) && _emergencies.unsent(e.id) == null;

  Future<void> _openEmergency(String id, {Emergency? preview}) async {
    _shown.add(id);
    if (_emergencyOpen == id) return; // elle s'est affichée d'elle-même pendant l'appui
    final alarm = preview != null && _rings(preview) && _shown.add(_alarmKey(preview));
    _emergencyOpen = id;
    await Navigator.push(context, appRoute<void>((_) => EmergencyScreen(center: _emergencies, id: id, preview: preview, user: widget.auth.user, alarm: alarm)));
    if (_emergencyOpen == id) _emergencyOpen = null;
    _emergencies.refresh();
  }

  void _openSos() => Navigator.push(context, appRoute<void>((_) => SosScreen(center: _emergencies, user: widget.auth.user), modal: true));

  /// Une alerte me concerne : elle s'affiche d'elle-même, une fois, par-dessus l'écran en cours.
  void _onEmergency() {
    if (!mounted) return;
    final sosOpen = _emergencies.sosOpen;
    if (sosOpen && _emergencies.pending != null) return;
    final sent = sosOpen ? null : _emergencies.takeSent();
    if (sent != null) {
      _openEmergency(sent.id, preview: sent);
      return;
    }
    for (final e in _emergencies.active) {
      final alarm = _rings(e);
      // L'écran SOS ouvert, seule une évacuation passe devant.
      final mine = alarm || !sosOpen && (e.mine == PersonStatus.waiting || (e.mine == null && e.lead && !e.drill));
      if (!mine || _emergencies.open.contains(e.id) || _shown.contains(alarm ? _alarmKey(e) : e.id)) continue;
      HapticFeedback.heavyImpact();
      if (!alarm) SystemSound.play(SystemSoundType.alert);
      _openEmergency(e.id, preview: e);
      return;
    }
  }

  Timer? _reloadSoon;

  /// Le serveur annonce un changement : l'écran concerné se relit, sans attendre le prochain passage.
  void _onLive(Set<String>? topics) {
    if (!mounted) return;
    bool any(Set<String> l) => topics == null || topics.any(l.contains);
    if (any(const {'emergencies'})) _emergencies.refresh();
    if (any(const {'notifications'})) _sync();
    if (any(const {'incidents'})) _checkEvacuation();
    if (any(const {'me', 'users'})) widget.auth.reload();
    if (any(const {'incidents', 'permits', 'ppe'})) {
      _reloadSoon?.cancel();
      _reloadSoon = Timer(const Duration(milliseconds: 300), () => _dashboard.currentState?.reload());
    }
  }

  /// J'ai quitté le formulaire avant la fin de l'analyse : la question s'affiche quand même.
  Future<void> _checkEvacuation() async {
    try {
      for (final i in await widget.repository.evacuations()) {
        if (!mounted) return;
        await AutoEvacuationScreen.show(context, widget.repository, i, mySites: widget.auth.user?.siteIds ?? const {});
      }
    } catch (_) {} // hors ligne, ou serveur plus ancien
  }

  /// La connexion revient : les rapports partent sans attendre le prochain passage.
  void _onNetwork() {
    if (!mounted) return;
    setState(() {});
    if (widget.repository.api.online.value) {
      if (!widget.repository.api.live.connected.value) widget.repository.api.live.refresh();
      _sync();
      _emergencies.refresh();
      _dashboard.currentState?.reload();
    }
  }

  bool get _inBackground => switch (WidgetsBinding.instance.lifecycleState) { null || AppLifecycleState.resumed || AppLifecycleState.inactive => false, _ => true };

  /// Rapports en attente + nombre de notifications non lues.
  Future<void> _sync() async {
    _outbox.owner = widget.auth.user?.id;
    final sent = await _outbox.flush().catchError((_) => <Incident>[]);
    if (sent.isNotEmpty) {
      _dashboard.currentState?.reload();
      if (_inBackground) {
        Device.alert(id: 'outbox', title: tr('Rapport envoyé'), body: tr('{0} envoyé (enregistré hors ligne)', [sent.map((i) => i.reference).join(', ')]));
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(sent.length == 1 ? tr('{0} envoyé (enregistré hors ligne)', [sent.first.reference]) : tr('{0} rapports hors ligne envoyés', [sent.length])),
        ));
      }
    }
    try {
      final r = await _notifications.list();
      if (!mounted) return;
      _setUnread(r.unread);
      final fresh = _watcher.fresh(r.items);
      if (fresh.isEmpty) return;
      // Trois bannières au plus ; au-delà, l'onglet Alertes a la liste.
      for (final n in fresh.take(3)) {
        _banners[n.id] = n;
        Device.alert(id: n.id, title: n.title, body: n.body);
      }
      if (_tab == 2) _notificationsKey.currentState?.reload();
    } catch (_) {}
  }

  /// Ouvre l'incident ou l'action concernés par une notification.
  Future<void> _openNotification(AppNotification n) async {
    if (n.actionId != null && n.kind.startsWith('action_')) {
      try {
        final a = await _actions.get(n.actionId!);
        if (!mounted) return;
        await Navigator.push(context, appRoute<bool>((_) => ActionDetailScreen(repository: _actions, action: a)));
        _actionsKey.currentState?.reload();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
    } else if (n.kind.startsWith('inspection_')) {
      final repo = InspectionsRepository(widget.repository.api);
      if (n.targetId == null) {
        await Navigator.push(context, appRoute<void>((_) => InspectionsScreen(repository: repo))); // plusieurs d'un coup
        return;
      }
      try {
        final i = await repo.get(n.targetId!);
        if (!mounted) return;
        await Navigator.push(context, appRoute<bool>((_) => InspectionFormScreen(repository: repo, inspection: i)));
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
    } else if (n.kind.startsWith('emergency_') && n.targetId != null) {
      await _openEmergency(n.targetId!);
    } else if (n.kind == 'weather_alert' || n.kind == 'weather_test') {
      await _openWeather(n.kind == 'weather_alert' ? n.targetId : null);
    } else if ((n.kind.startsWith('permit_') || n.kind == 'weather_permit') && n.targetId != null) {
      await Navigator.push(context,
          appRoute<void>((_) => PermitDetailScreen(repository: PermitsRepository(widget.repository.api), permitId: n.targetId!)));
      _dashboard.currentState?.reload();
    } else if (n.kind.startsWith('ppe_')) {
      final manage = const {'ppe_requested', 'ppe_low_stock', 'ppe_check_due'}.contains(n.kind);
      await Navigator.push(context,
          appRoute<void>((_) => PpeScreen(repository: PpeRepository(widget.repository.api), user: widget.auth.user, manage: manage)));
      _dashboard.currentState?.reload();
    } else if (n.kind == 'handover_posted') {
      await Navigator.push(context, appRoute<void>((_) => HandoversScreen(repository: HandoversRepository(widget.repository.api))));
    } else if (n.incidentId != null) {
      await Navigator.push(context, appRoute<void>((_) => IncidentDetailScreen(repository: widget.repository, incidentId: n.incidentId!)));
      _dashboard.currentState?.reload();
    } else {
      // Le serveur peut être plus récent que l'application : un appui sans effet laisserait croire à une panne.
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('À ouvrir sur le site web, ou dans une version plus récente de DerrickSafe.'))));
    }
  }

  Future<void> _openWeather(String? siteId) => Navigator.push(
      context, appRoute<void>((_) => WeatherScreen(repository: WeatherRepository(widget.repository.api), siteId: siteId, mySites: widget.auth.user?.siteIds ?? const {})));

  /// Page d'un site ; sans [siteId], le premier des miens.
  Widget _siteScreen([String? siteId]) => SiteScreen(
        repository: SiteBoardRepository(widget.repository.api),
        incidents: widget.repository,
        user: widget.auth.user,
        siteId: siteId,
        onEmergency: _openEmergency,
        onWeather: _openWeather,
      );

  /// Le formulaire s'ouvre depuis l'élément touché : bouton « + » ou carte du haut.
  Future<void> _newReport(BuildContext from, {double radius = 26}) async {
    await openFrom<void>(from, (_) => NewIncidentScreen(repository: widget.repository, outbox: _outbox, mySites: widget.auth.user?.siteIds ?? const {}), radius: radius, modal: true);
    _dashboard.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: Builder(builder: (context) => Stack(children: [
        Positioned.fill(child: NotificationListener<ScrollNotification>(onNotification: _onScroll, child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: switch (_tab) {
          0 => _Dashboard(
              key: _dashboard,
              auth: widget.auth,
              repository: widget.repository,
              outbox: _outbox,
              unread: _unread,
              onNew: _newReport,
              onWeather: _openWeather,
              site: _siteScreen,
              onBell: () => _show(2),
              onProfile: () => _show(3),
              onSos: _openSos,
            ),
          1 => ActionsScreen(key: _actionsKey, repository: _actions),
          2 => NotificationsScreen(
              key: _notificationsKey,
              repository: _notifications,
              onOpen: _openNotification,
              onUnreadChanged: _setUnread,
            ),
          _ => _Profile(key: const ValueKey('profile'), auth: widget.auth, outbox: _outbox),
        },
      ))),
        // Au-dessus de la barre d'onglets, sur tous les onglets.
        Positioned(
          left: 16,
          right: 16,
          bottom: MediaQuery.paddingOf(context).bottom + (isIos ? 8 : 40),
          child: EmergencyBanner(center: _emergencies, onSos: _openSos, onOpen: (e) => _openEmergency(e.id, preview: e)),
        ),
      ])),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      floatingActionButton: isIos ? null : Builder(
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
            border: Border.all(color: SafeLensColors.card, width: 5),
            boxShadow: SafeLensShadows.glow(SafeLensColors.orange),
          ),
          child: const AppIcon(Icons.add_rounded, color: Colors.white, size: 32),
        ),
        ),
      ).animate().scale(delay: 200.ms, duration: 350.ms, curve: Curves.easeOutCubic),
      bottomNavigationBar: isIos
          ? _GlassTabBar(index: _tab, unread: _unread, small: _reading, onChanged: (i) => _show(i), onExpand: () => setState(() => _reading = false), onNew: _newReport)
          : _BottomBar(index: _tab, unread: _unread, onChanged: (i) => setState(() => _tab = i)),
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
              backgroundColor: SafeLensColors.action,
              child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              decoration: BoxDecoration(
                color: on ? SafeLensColors.softOrange : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: AnimatedScale(
                scale: on ? 1.12 : 1,
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
                child: AppIcon(on ? active : icon, color: on ? SafeLensColors.orange : SafeLensColors.muted),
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
        color: SafeLensColors.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [BoxShadow(color: SafeLensColors.night.withValues(alpha: 0.1), blurRadius: 30, offset: const Offset(0, -4))],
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

/// Barre d'onglets de l'iPhone : verre flottant, et le « + » à part, sous le pouce.
/// [small] : on lit une liste vers le bas, la barre se replie sur l'onglet en cours et laisse la place au contenu.
class _GlassTabBar extends StatefulWidget {
  const _GlassTabBar({required this.index, required this.unread, required this.small, required this.onChanged, required this.onExpand, required this.onNew});

  final int index;
  final int unread;
  final bool small;
  final ValueChanged<int> onChanged;
  final VoidCallback onExpand;
  final void Function(BuildContext from) onNew;

  @override
  State<_GlassTabBar> createState() => _GlassTabBarState();
}

class _GlassTabBarState extends State<_GlassTabBar> with SingleTickerProviderStateMixin {
  static const _height = 62.0;

  /// 0 : barre entière, 1 : repliée.
  late final _fold = AnimationController.unbounded(vsync: this, value: widget.small ? 1 : 0);

  @override
  void didUpdateWidget(_GlassTabBar old) {
    super.didUpdateWidget(old);
    if (old.small == widget.small) return;
    final to = widget.small ? 1.0 : 0.0;
    if (Motion.reduced(context)) {
      _fold.value = to;
    } else {
      // Repart de la forme à l'écran, avec sa vitesse : on peut changer d'avis en route.
      _fold.animateWith(SpringSimulation(Springs.of(response: 0.36), _fold.value, to, _fold.velocity));
    }
  }

  @override
  void dispose() {
    _fold.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tabs = [
      (Icons.home_outlined, Icons.home_rounded, tr('Accueil'), 0),
      (Icons.assignment_turned_in_outlined, Icons.assignment_turned_in_rounded, tr('Actions'), 0),
      (Icons.notifications_none_rounded, Icons.notifications_rounded, tr('Alertes'), widget.unread),
      (Icons.person_outline_rounded, Icons.person_rounded, tr('Profil'), 0),
    ];
    Widget icon(IconData i, Color color, int badge) => Badge(
          isLabelVisible: badge > 0,
          label: Text(badge > 9 ? '9+' : '$badge'),
          backgroundColor: const Color(0xFFD92D45),
          child: AppIcon(i, color: color, size: 24),
        );

    final row = LensRow(
      count: tabs.length,
      index: widget.index,
      onChanged: widget.onChanged,
      lens: DecoratedBox(
        decoration: BoxDecoration(color: SafeLensColors.lens, borderRadius: BorderRadius.circular(999)),
      ),
      builder: (_, i, near) {
        final (off, on, label, badge) = tabs[i];
        final color = Color.lerp(SafeLensColors.ink, SafeLensColors.onLens, near)!;
        return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          icon(near > 0.5 ? on : off, color, badge),
          const SizedBox(height: 2),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: TextStyle(fontSize: 10.5, letterSpacing: 0, fontWeight: near > 0.5 ? FontWeight.w700 : FontWeight.w600, color: color))),
          ),
        ]);
      },
    );
    final (_, active, name, badge) = tabs[widget.index];

    // Même distance des trois bords, dans l'arrondi de l'écran.
    final edge = MediaQuery.paddingOf(context).bottom > 20 ? 21.0 : 14.0;
    // Le fondu commence sous la barre : la bannière d'urgence, juste au-dessus, reste nette.
    return BottomActions(rise: 0, child: Padding(
      padding: EdgeInsets.fromLTRB(edge, 6, edge, edge),
      child: Row(children: [
        Expanded(
          child: LayoutBuilder(
            builder: (_, c) => AnimatedBuilder(
              animation: _fold,
              builder: (_, __) {
                final f = _fold.value.clamp(0.0, 1.0);
                final full = c.maxWidth;
                return Align(
                  alignment: AlignmentDirectional.centerStart,
                  heightFactor: 1,
                  child: SizedBox(
                    width: full + (_height - full) * f,
                    height: _height,
                    child: Glass(
                      child: Stack(alignment: Alignment.center, children: [
                        if (f < 0.6)
                          Positioned.fill(
                            child: Opacity(
                              opacity: 1 - f / 0.6,
                              // La largeur entière est gardée pendant le repli : les onglets ne se tassent pas.
                              child: OverflowBox(
                                alignment: AlignmentDirectional.centerStart.resolve(Directionality.of(context)),
                                minWidth: full,
                                maxWidth: full,
                                child: Padding(padding: const EdgeInsets.all(4), child: IgnorePointer(ignoring: widget.small, child: row)),
                              ),
                            ),
                          ),
                        if (f > 0.4)
                          Positioned.fill(
                            child: Opacity(
                              opacity: (f - 0.4) / 0.6,
                              child: Semantics(
                                button: true,
                                label: name,
                                hint: tr('Afficher les onglets'),
                                onTap: widget.onExpand,
                                excludeSemantics: true,
                                child: GestureDetector(
                                  key: const Key('expand-tabs'),
                                  behavior: HitTestBehavior.opaque,
                                  onTap: widget.onExpand,
                                  child: Center(child: icon(active, SafeLensColors.onLens, badge)),
                                ),
                              ),
                            ),
                          ),
                      ]),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(width: 8),
        Builder(
          builder: (from) => GlassButton(
            key: const Key('new-report'),
            icon: Icons.add_rounded,
            label: tr('Nouveau signalement'),
            size: _height,
            color: SafeLensColors.action,
            onTap: () {
              HapticFeedback.lightImpact();
              widget.onNew(from);
            },
          ),
        ),
      ]),
    ));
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
    required this.onWeather,
    required this.site,
    required this.onBell,
    required this.onProfile,
    required this.onSos,
    this.unread = 0,
  });

  final AuthController auth;
  final IncidentsRepository repository;
  final Outbox outbox;
  final void Function(BuildContext from) onNew;
  final void Function(String siteId) onWeather;
  final Widget Function() site;
  final VoidCallback onBell;
  final VoidCallback onProfile;
  final VoidCallback onSos;
  final int unread;

  @override
  State<_Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<_Dashboard> {
  String get _siteLabel => widget.auth.user?.siteIds.length == 1 ? tr('Mon site') : tr('Sites');

  Future<void> _module(Widget screen) async {
    await Navigator.push(context, appRoute<void>((_) => screen));
    reload();
  }

  final _weather = GlobalKey<WeatherCardState>();

  Widget _weatherCard(User? user, EdgeInsets margin) => SliverToBoxAdapter(
        child: WeatherCard(key: _weather, repository: WeatherRepository(widget.repository.api), mySites: user?.siteIds ?? const {}, onOpen: widget.onWeather, margin: margin),
      );

  /// Accueil de l'iPhone : grand titre, carte photo, chiffres, modules en liste, puis les signalements.
  Widget _iosBody(User? user, {int? thisMonth, int? toFix, int? closed, List<Incident>? shown}) {
    final api = widget.repository.api;
    const gap = SliverToBoxAdapter(child: SizedBox(height: 20));
    Widget box(Widget child) => SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 16), sliver: SliverToBoxAdapter(child: child));
    return RefreshIndicator.adaptive(
      onRefresh: reload,
      edgeOffset: 120,
      child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()), slivers: [
        LargeTitle(
          title: tr('Accueil'),
          subtitle: [user?.fullName, user?.role.label].whereType<String>().join(' · '),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            SosPill(onTap: widget.onSos),
            const SizedBox(width: 8),
            Semantics(button: true, label: tr('Profil'), excludeSemantics: true, onTap: widget.onProfile, child: Pressable(onTap: widget.onProfile, scale: 0.92, child: Avatar(name: user?.fullName ?? '?', photo: widget.auth.photo, size: 44))),
          ]),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 14)),
        SliverToBoxAdapter(child: _OutboxBanner(outbox: widget.outbox, onSent: reload)),
        box(Builder(
          builder: (from) => Semantics(
            button: true,
            child: Pressable(
              scale: 0.98,
              onTap: () => widget.onNew(from),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(SafeLensRadius.card),
                // Au moins 168 : la carte grandit avec « Taille du texte » de l'iPhone.
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 168),
                  child: Stack(alignment: Alignment.bottomCenter, children: [
                    const Positioned.fill(child: PhotoBackdrop(photo: Photos.pumpjack, dust: Dust.none, parallax: false, overlay: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x33181A1E), Color(0xE60E262E)]))),
                    Padding(
                      padding: const EdgeInsets.all(18),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Expanded(
                          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(tr('Nouveau signalement'), style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 3),
                            Text(tr('Une photo, une note vocale, et c’est envoyé'), style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 14.5, height: 1.3)),
                          ]),
                        ),
                        const SizedBox(width: 12),
                        Container(
                          width: 48,
                          height: 48,
                          decoration: const BoxDecoration(color: SafeLensColors.action, shape: BoxShape.circle),
                          child: const AppIcon(Icons.add_a_photo_rounded, color: Colors.white, size: 23),
                        ),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        )),
        _weatherCard(user, const EdgeInsets.fromLTRB(16, 20, 16, 0)),
        gap,
        box(AppCard(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
          child: IntrinsicHeight(
            child: Row(children: [
              _Figure(thisMonth, tr('Ce mois'), SafeLensColors.brandPetrol),
              VerticalDivider(width: 1, color: SafeLensColors.line),
              _Figure(toFix, tr('À corriger'), SafeLensColors.amber),
              VerticalDivider(width: 1, color: SafeLensColors.line),
              _Figure(closed, tr('Clôturés'), SafeLensColors.teal),
            ]),
          ),
        )),
        gap,
        box(AppGroup(children: [
          if (reviews(user)) AppRow(key: const Key('tile-review'), icon: Icons.verified_rounded, color: SafeLensColors.orange, title: tr('Rapports à traiter'), badge: _reviewTodo, onTap: () => _module(ReviewScreen(repository: widget.repository, user: user!))),
          AppRow(key: const Key('tile-inspections'), icon: Icons.checklist_rounded, color: const Color(0xFF34A853), title: tr('Inspections'), onTap: () => _module(InspectionsScreen(repository: InspectionsRepository(api)))),
          AppRow(key: const Key('tile-permits'), icon: Icons.assignment_rounded, color: SafeLensColors.action, title: tr('Permis'), badge: _permitsTodo, onTap: () => _module(PermitsScreen(repository: PermitsRepository(api), mySites: user?.siteIds ?? const {}))),
          AppRow(key: const Key('tile-ppe'), icon: Icons.health_and_safety_rounded, color: const Color(0xFF1784E0), title: tr('EPI'), badge: _ppeTodo, onTap: () => _module(PpeScreen(repository: PpeRepository(api), user: user))),
          AppRow(key: const Key('tile-site'), icon: Icons.map_rounded, color: const Color(0xFFB7791F), title: _siteLabel, onTap: () => _module(widget.site())),
          AppRow(key: const Key('tile-handover'), icon: Icons.record_voice_over_rounded, color: SafeLensColors.brandPetrol, title: tr('Passation'), onTap: () => _module(HandoversScreen(repository: HandoversRepository(api)))),
        ])),
        const SliverToBoxAdapter(child: SizedBox(height: 28)),
        box(SectionTitle(tr('Mes signalements'), action: _items == null ? null : tr('{0} au total', [_items!.length]))),
        const SliverToBoxAdapter(child: SizedBox(height: 12)),
        box(AppSegmented<_Filter>(segments: {for (final f in _Filter.values) f: f.label}, value: _filter, onChanged: (f) => setState(() => _filter = f))),
        const SliverToBoxAdapter(child: SizedBox(height: 12)),
        if (_error != null)
          SliverToBoxAdapter(child: EmptyState(icon: Icons.wifi_off_rounded, text: _error!, action: tr('Réessayer'), onAction: reload))
        else if (shown == null)
          const SliverToBoxAdapter(child: SkeletonList(height: 88))
        else if (shown.isEmpty)
          SliverToBoxAdapter(
            child: EmptyState(
              icon: Icons.inbox_outlined,
              text: _filter == _Filter.all ? tr('Aucun signalement pour l’instant.\nAppuyez sur « + » pour en créer un.') : tr('Rien dans cette catégorie.'),
            ),
          )
        else
          box(AppGroup(inset: 88, children: [
            for (final i in shown)
              _IosReport(
                incident: i,
                imageUrl: i.photos.isEmpty ? null : api.absolute(i.photos.first.url),
                headers: _headers,
                onTap: () => _open(i),
              ),
          ])),
        const SliverToBoxAdapter(child: SizedBox(height: 130)),
      ]),
    );
  }

  List<Incident>? _items;
  String? _error;
  Map<String, String> _headers = const {};
  int _permitsTodo = 0;
  int _ppeTodo = 0;
  int _reviewTodo = 0;
  _Filter _filter = _Filter.all;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    _weather.currentState?.reload();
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
      if (mounted) setState(() => _error = errorText(e));
    }
    final me = widget.auth.user;
    if (me != null && reviews(me)) {
      try {
        final r = await widget.repository.toReview(me, limit: 1);
        if (mounted) setState(() => _reviewTodo = r.total);
      } catch (_) {}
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
      appRoute<void>((_) => IncidentDetailScreen(repository: widget.repository, incidentId: i.id, preview: i, headers: _headers)),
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
    if (isIos) return _iosBody(user, thisMonth: thisMonth, toFix: toFix, closed: closed, shown: shown);

    return RefreshIndicator.adaptive(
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
                        Avatar(name: user?.fullName ?? '?', photo: widget.auth.photo),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(tr('Bonjour,'), style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 14)),
                            Text(user?.fullName ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w700)),
                          ]),
                        ),
                        SosPill(onTap: widget.onSos),
                        const SizedBox(width: 10),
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
                          const AppIcon(Icons.badge_outlined, color: Colors.white, size: 15),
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
                _Stat(order: 0, value: thisMonth, label: tr('Ce mois'), icon: Icons.description_outlined, color: SafeLensColors.petrol, soft: SafeLensColors.softPetrol),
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
                  gradient: SafeLensGradients.petrol,
                  borderRadius: BorderRadius.circular(26),
                  boxShadow: SafeLensShadows.glow(SafeLensColors.petrol),
                ),
                child: Row(children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(18)),
                    child: const AppIcon(Icons.add_a_photo_rounded, color: Colors.white, size: 26),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('Nouveau signalement'), style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(tr('Une photo, une note vocale, et c’est envoyé'), style: const TextStyle(color: Colors.white, fontSize: 12.5)),
                    ]),
                  ),
                  const AppIcon(Icons.chevron_right_rounded, color: Colors.white),
                ]),
              ),
              ),
            ).animate().fadeIn(delay: 250.ms).slideY(begin: 0.2),
          ),
        ),
        _weatherCard(user, const EdgeInsets.fromLTRB(16, 12, 16, 0)),
        if (reviews(user))
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            sliver: SliverToBoxAdapter(
              child: _Tile(
                key: const Key('tile-review'),
                icon: Icons.verified_rounded,
                color: SafeLensColors.orange,
                label: tr('Rapports à traiter'),
                todo: _reviewTodo,
                onTap: (from) async {
                  await openFrom<void>(from, (_) => ReviewScreen(repository: widget.repository, user: user!));
                  reload();
                },
              ).animate().fadeIn(delay: 300.ms),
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
                  color: SafeLensColors.petrol,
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
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          sliver: SliverToBoxAdapter(
            child: _Tile(
              key: const Key('tile-site'),
              icon: Icons.map_rounded,
              color: SafeLensColors.petrol,
              label: _siteLabel,
              onTap: (from) async {
                await openFrom<void>(from, (_) => widget.site());
                reload();
              },
            ).animate().fadeIn(delay: 420.ms),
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
                          color: f == _filter ? SafeLensColors.ink : SafeLensColors.card,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: f == _filter ? SafeLensColors.ink : SafeLensColors.line),
                        ),
                        child: Text(f.label,
                            style: TextStyle(
                              color: f == _filter ? SafeLensColors.card : SafeLensColors.muted,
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

/// Chiffre du tableau de bord de l'iPhone.
class _Figure extends StatelessWidget {
  const _Figure(this.value, this.label, this.color);

  final int? value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(children: [
          Text(value == null ? '–' : '$value', style: TextStyle(fontSize: 28, height: 1.1, fontWeight: FontWeight.w700, color: SafeLensColors.readable(color))),
          const SizedBox(height: 3),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: SafeLensColors.muted, fontSize: 13)),
        ]),
      );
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
          if (n == 0) return outbox.repository.api.online.value ? const SizedBox.shrink() : const _OfflineStrip();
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
                  AppIcon(Icons.cloud_upload_outlined, color: SafeLensColors.readable(SafeLensColors.sky, on: SafeLensColors.softSky)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(tr('{0} rapport{1} en attente d’envoi', [n, n > 1 ? 's' : '']),
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  outbox.flushing
                      ? const Spinner()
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
                    style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5)),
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

/// Sans réseau, rien en attente : on dit que signaler reste possible.
class _OfflineStrip extends StatelessWidget {
  const _OfflineStrip();

  @override
  Widget build(BuildContext context) => Padding(
        key: const Key('offline-strip'),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: SafeLensColors.softAmber, borderRadius: BorderRadius.circular(20)),
          child: Row(children: [
            AppIcon(Icons.wifi_off_rounded, size: 20, color: SafeLensColors.onAmber),
            const SizedBox(width: 12),
            Expanded(
              child: Text(tr('Hors ligne. Vous pouvez signaler : tout partira au retour du réseau.'), style: TextStyle(color: SafeLensColors.onAmber, fontWeight: FontWeight.w600, height: 1.3)),
            ),
          ]),
        ),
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
          child: AppIcon(icon, color: Colors.white, size: 22),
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
                  textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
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
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, height: 1.1)),
            ),
            Text(label, style: TextStyle(color: SafeLensColors.muted, fontSize: 12, fontWeight: FontWeight.w500)),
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
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: SafeLensColors.muted, fontSize: 12)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [StatusChip(i.status), SeverityChip(i.severity)]),
          ]),
        ),
        AppIcon(Icons.chevron_right_rounded, color: SafeLensColors.muted),
      ]),
    );
  }
}

/// Signalement dans la liste groupée de l'iPhone.
class _IosReport extends StatelessWidget {
  const _IosReport({required this.incident, required this.imageUrl, required this.headers, required this.onTap});

  final Incident incident;
  final String? imageUrl;
  final Map<String, String> headers;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final i = incident;
    return InkWell(
      onTap: onTap,
      highlightColor: SafeLensColors.line,
      splashColor: Colors.transparent,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
        child: Row(children: [
          Hero(
            tag: 'incident-photo-${i.id}',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(width: 60, height: 60, child: _Thumb(url: imageUrl, headers: headers, incident: i)),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(i.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
              const SizedBox(height: 2),
              Text('${i.reference} · ${formatDateTime(i.occurredAt)}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: SafeLensColors.muted, fontSize: 13)),
              const SizedBox(height: 7),
              Wrap(spacing: 6, runSpacing: 6, children: [StatusChip(i.status), SeverityChip(i.severity)]),
            ]),
          ),
          const SizedBox(width: 8),
          AppIcon(Icons.chevron_right_rounded, color: SafeLensColors.hint, size: 17),
        ]),
      ),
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
      child: AppIcon(incident.type.icon, color: incident.severity.color, size: 30),
    );
    if (url == null) return fallback;
    return Image.network(url!, headers: headers, fit: BoxFit.cover, errorBuilder: (_, __, ___) => fallback);
  }
}

class _Profile extends StatelessWidget {
  const _Profile({super.key, required this.auth, required this.outbox});

  final AuthController auth;
  final Outbox outbox;

  /// Des rapports hors ligne seraient perdus : on prévient avant de se déconnecter.
  Future<void> _logout(BuildContext context) async {
    if (outbox.pending > 0 &&
        !await confirmDialog(
          context,
          title: tr('Rapports non envoyés'),
          text: tr('{0} rapport(s) attendent le réseau. Ils seront envoyés à votre prochaine connexion sur ce téléphone.', [outbox.pending]),
          action: tr('Se déconnecter'),
          danger: true,
        )) {
      return;
    }
    auth.logout();
  }

  Widget _iosBody(BuildContext context) {
    final u = auth.user;
    return CustomScrollView(slivers: [
      LargeTitle(title: tr('Profil')),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 130),
        sliver: SliverList.list(children: [
          AppGroup(children: [
            InkWell(
              key: const Key('account'),
              onTap: () => Navigator.push(context, appRoute<void>((_) => AccountScreen(auth: auth))),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  Avatar(name: u?.fullName ?? '?', photo: auth.photo, size: 58),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(u?.fullName ?? '', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(tr('Photo, nom, mot de passe, appareils'), style: TextStyle(color: SafeLensColors.muted, fontSize: 13.5)),
                    ]),
                  ),
                  AppIcon(Icons.chevron_right_rounded, color: SafeLensColors.hint, size: 17),
                ]),
              ),
            ),
            AppRow(icon: Icons.badge_outlined, color: SafeLensColors.brandPetrol, title: tr('Rôle'), value: u?.role.label ?? ''),
          ]),
          const SizedBox(height: 24),
          SettingsCards(api: auth.api, onLanguage: (l) => auth.account.setLanguage(l.name).catchError((_) {})),
          const SizedBox(height: 24),
          AppGroup(children: [AppRow(icon: Icons.logout_rounded, color: const Color(0xFFD92D45), title: tr('Se déconnecter'), danger: true, onTap: () => _logout(context))]),
        ]),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    if (isIos) return _iosBody(context);
    final u = auth.user;
    return ListView(padding: EdgeInsets.zero, children: [
      SizedBox(
        height: 260,
        child: GradientHeader(
          photo: Photos.dunes,
          child: SafeArea(
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Avatar(name: u?.fullName ?? '?', photo: auth.photo).animate().scale(curve: Curves.easeOutCubic, duration: 350.ms),
                const SizedBox(height: 12),
                Text(u?.fullName ?? '', style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700)),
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
              SoftIcon(Icons.badge_outlined, color: SafeLensColors.petrol, background: SafeLensColors.softPetrol),
              const SizedBox(width: 12),
              Expanded(child: Text(tr('Rôle'), style: TextStyle(color: SafeLensColors.muted))),
              Text(u?.role.label ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
          ),
          const SizedBox(height: 12),
          AppCard(
            key: const Key('account'),
            onTap: () => Navigator.push(context, appRoute<void>((_) => AccountScreen(auth: auth))),
            child: Row(children: [
              SoftIcon(Icons.manage_accounts_outlined, color: SafeLensColors.orange, background: SafeLensColors.softOrange),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('Mon compte'), style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(tr('Photo, nom, mot de passe, appareils'), style: TextStyle(color: SafeLensColors.muted, fontSize: 13)),
                ]),
              ),
              AppIcon(Icons.chevron_right_rounded, color: SafeLensColors.muted),
            ]),
          ),
          const SizedBox(height: 12),
          SettingsCards(api: auth.api, onLanguage: (l) => auth.account.setLanguage(l.name).catchError((_) {})),
          const SizedBox(height: 12),
          AppCard(
            onTap: () => _logout(context),
            child: Row(children: [
              SoftIcon(Icons.logout_rounded, color: SafeLensColors.red, background: SafeLensColors.softRed),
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
              child: Text('$todo', semanticsLabel: tr('{0} à faire', [todo]), style: TextStyle(color: SafeLensColors.readable(SafeLensColors.orange, on: SafeLensColors.softOrange), fontWeight: FontWeight.w700, fontSize: 12.5)),
            ),
        ]),
      );
}
