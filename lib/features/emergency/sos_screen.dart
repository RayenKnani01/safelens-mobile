import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../core/adaptive.dart';
import '../../core/device.dart';
import '../../core/forms.dart';
import '../../core/i18n.dart';
import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../auth/user.dart';
import '../sites/site.dart';
import '../sites/site_board.dart';
import '../sites/site_picker_screen.dart';
import '../sites/site_plan.dart';
import 'emergency.dart';
import 'emergency_screen.dart';

/// Entrée de l'urgence, toujours visible en haut de l'accueil.
class SosPill extends StatelessWidget {
  const SosPill({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: tr('Urgence'),
        excludeSemantics: true,
        onTap: onTap,
        child: Pressable(
          key: const Key('sos'),
          onTap: onTap,
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: emergencyRed, borderRadius: BorderRadius.circular(999), border: isIos ? null : Border.all(color: Colors.white.withValues(alpha: 0.7), width: 1.5)),
            child: const Text('SOS', style: TextStyle(color: Colors.white, fontSize: 15, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: 0.6)),
          ),
        ),
      );
}

/// Appel à l'aide : un bouton à maintenir. L'alerte part même sans GPS, et reste en attente même sans réseau.
class SosScreen extends StatefulWidget {
  const SosScreen({super.key, required this.center, this.user, this.locate = locateMe, this.sites, this.showMap = true});

  final EmergencyCenter center;
  final User? user;
  final Locate locate;
  final SitesRepository? sites;

  /// false dans les tests (pas de tuiles réseau).
  final bool showMap;

  @override
  State<SosScreen> createState() => _SosScreenState();
}

class _SosScreenState extends State<SosScreen> with FormRunner {
  late final SitesRepository _repository = widget.sites ?? SitesRepository(widget.center.repository.api);
  StreamSubscription<Fix>? _gps;
  Timer? _retry;
  Fix? _fix;
  bool _searching = true;
  List<Site> _sites = const [];
  Site? _site;
  bool _chosen = false;

  EmergencyCenter get _center => widget.center;
  Set<String> get _mine => widget.user?.siteIds ?? const {};

  @override
  void initState() {
    super.initState();
    _center
      ..sosOpen = true
      ..addListener(_follow);
    _loadSites();
    _gps = widget.locate().listen((f) {
      _fix = f;
      _center.improve(f);
      _loadSites();
    }, onDone: () => mounted ? setState(() => _searching = false) : null);
    _retry = Timer.periodic(const Duration(seconds: 5), (_) => _center.pending == null ? null : _center.send());
  }

  @override
  void dispose() {
    _center
      ..sosOpen = false
      ..removeListener(_follow);
    _gps?.cancel();
    _retry?.cancel();
    super.dispose();
  }

  Future<void> _loadSites() async {
    try {
      final all = await _repository.list(lat: _fix?.lat, lng: _fix?.lng);
      if (!mounted) return;
      setState(() {
        _sites = all;
        if (!_chosen) _site = emergencySite(all, _mine);
      });
    } catch (_) {} // le serveur trouvera le site
  }

  /// Le serveur a reçu le SOS : on passe à l'appel.
  void _follow() {
    if (!mounted) return;
    final e = _center.takeSent();
    if (e == null) return setState(() {});
    HapticFeedback.heavyImpact();
    _open(e);
  }

  void _open(Emergency e) => Navigator.pushReplacement(
      context, appRoute<void>((_) => EmergencyScreen(center: _center, id: e.id, preview: e, user: widget.user, locate: widget.locate, showMap: widget.showMap)));

  void _sos() {
    HapticFeedback.heavyImpact();
    _center.sos(PendingSos(uuid: const Uuid().v4(), at: DateTime.now(), siteId: _site?.id, siteName: _site?.name, fix: _fix));
  }

  Future<void> _chooseSite() async {
    final own = _sites.where((s) => _mine.contains(s.id)).toList();
    var picked = own.isEmpty
        ? null
        : await chooseAction<Site?>(context, title: tr('Site à prévenir'), [
            for (final s in own) (value: s, label: s.name, icon: s.kind.icon),
            (value: const Site(id: '', name: '', kind: SiteKind.field), label: tr('Un autre site'), icon: Icons.map_rounded),
          ]);
    if (own.isNotEmpty && picked == null) return;
    if (!mounted) return;
    if (picked == null || picked.id.isEmpty) {
      picked = await Navigator.push<Site>(context, appRoute<Site>((_) => SitePickerScreen(repository: _repository, lat: _fix?.lat, lng: _fix?.lng, selectedId: _site?.id, mine: _mine, showMap: widget.showMap)));
    }
    if (picked == null || !mounted) return;
    setState(() {
      _site = picked;
      _chosen = true;
    });
    _center.chooseSite(picked);
  }

  Future<void> _evacuate({required bool drill}) async {
    final s = _site;
    if (s == null) return _chooseSite();
    final ok = await confirmDialog(
      context,
      title: drill ? tr('Lancer un exercice ?') : tr('Faire évacuer le site ?'),
      text: drill
          ? tr('{0} : tout le monde reçoit une alerte marquée « Exercice » et doit répondre à l’appel.', [s.name])
          : tr('{0} : tout le monde reçoit une alerte et doit répondre à l’appel.', [s.name]),
      action: drill ? tr('Lancer') : tr('Faire évacuer'),
      danger: !drill,
    );
    if (!ok || !mounted) return;
    Emergency? e;
    await run(() async => e = await _center.repository.start(sos: false, siteId: s.id, drill: drill));
    if (e == null || !mounted) return;
    unawaited(_center.refresh());
    _open(e!);
  }

  @override
  Widget build(BuildContext context) {
    final p = _center.pending;
    final s = _site;
    final leads = s != null && (widget.user?.decidesOn(s.id) ?? false);
    return Scaffold(
      appBar: TopBar(title: tr('Urgence')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        if (p == null) ...[
          if (_center.active.isNotEmpty) ...[
            EmergencyBanner(center: _center, onSos: () {}, onOpen: _open),
            const SizedBox(height: 16),
          ],
          Text(tr('Besoin d’aide ?'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(tr('Maintenez le bouton. Tout le site reçoit votre position.'), textAlign: TextAlign.center, style: TextStyle(color: SafeLensColors.muted, fontSize: 16, height: 1.35)),
          const SizedBox(height: 22),
          Center(child: HoldButton(key: const Key('sos-hold'), onDone: _sos)),
          const SizedBox(height: 26),
          AppGroup(children: [
            AppRow(
              key: const Key('sos-site'),
              icon: Icons.apartment_rounded,
              color: s == null ? SafeLensColors.action : const Color(0xFF1784E0),
              title: s?.name ?? tr('Choisir le site'),
              subtitle: s == null ? tr('Sinon, votre position l’indiquera') : tr('Site prévenu'),
              onTap: _chooseSite,
            ),
            AppRow(
              icon: Icons.my_location_rounded,
              color: _fix == null ? const Color(0xFF8E8E93) : const Color(0xFF34A853),
              title: _fix != null
                  ? (_fix!.accuracy == null ? tr('Position trouvée') : tr('Position trouvée (à {0} m près)', [_fix!.accuracy!.round()]))
                  : _searching
                      ? tr('Recherche de votre position…')
                      : tr('Position introuvable'),
              subtitle: _fix != null || _searching ? null : tr('L’alerte part quand même, avec votre nom et le site.'),
            ),
          ]),
        ] else
          _Waiting(pending: p, onSite: _chooseSite, onCancel: _center.cancel),
        const SizedBox(height: 24),
        CallGroup(sitePhone: s?.emergencyPhone ?? '', first: p != null),
        if (s != null && s.hasPlan) ...[
          const SizedBox(height: 12),
          AppGroup(children: [
            AppRow(
              key: const Key('sos-plan'),
              icon: Icons.map_rounded,
              color: SafeLensColors.brandPetrol,
              title: tr('Plan du site'),
              subtitle: s.assemblyPoint.isEmpty ? tr('Zones, issues et secours') : tr('Rassemblement : {0}', [s.assemblyPoint]),
              onTap: () => Navigator.push(context, appRoute<void>((_) => PlanScreen(repository: SiteBoardRepository(_repository.api), siteId: s.id, only: MarkerKind.assembly))),
            ),
          ]),
        ],
        if (leads && p == null) ...[
          const SizedBox(height: 24),
          AppGroup(children: [
            AppRow(key: const Key('evacuate'), icon: Icons.campaign_rounded, color: emergencyRed, title: tr('Faire évacuer le site'), subtitle: tr('Puis savoir qui est sorti'), onTap: busy ? null : () => _evacuate(drill: false)),
            AppRow(key: const Key('drill'), icon: Icons.groups_rounded, color: drillBlue, title: tr('Lancer un exercice'), subtitle: tr('Même déroulement, annoncé comme exercice'), onTap: busy ? null : () => _evacuate(drill: true)),
          ]),
          FormError(error),
        ],
        const SizedBox(height: 18),
        Text(tr('DerrickSafe s’ajoute à l’alarme, à la radio et au plan d’urgence du site. Il ne les remplace pas.'),
            textAlign: TextAlign.center, style: TextStyle(color: SafeLensColors.muted, fontSize: 13, height: 1.4)),
      ]),
    );
  }
}

/// Le SOS n'est pas encore parti : c'est dit en premier, avec ce qu'il reste à faire.
class _Waiting extends StatelessWidget {
  const _Waiting({required this.pending, required this.onSite, required this.onCancel});

  final PendingSos pending;
  final VoidCallback onSite, onCancel;

  @override
  Widget build(BuildContext context) {
    final p = pending;
    return Semantics(
      liveRegion: true,
      child: Container(
        key: const Key('sos-waiting'),
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 14),
        decoration: BoxDecoration(color: emergencyRed, borderRadius: BorderRadius.circular(SafeLensRadius.card)),
        child: Column(children: [
          if (p.needsSite || p.refused != null) const AppIcon(Icons.error_outline_rounded, color: Colors.white, size: 40) else const Spinner(color: Colors.white, size: 34),
          const SizedBox(height: 14),
          Text(tr('Votre SOS n’est pas encore parti'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700, height: 1.2)),
          const SizedBox(height: 8),
          Text(
            p.needsSite
                ? tr('Choisissez le site à prévenir.')
                : p.refused ?? tr('Pas de réponse du serveur. DerrickSafe réessaie toutes les 5 secondes : gardez l’application ouverte, et appelez.'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.4),
          ),
          const SizedBox(height: 14),
          if (p.needsSite) _button(const Key('sos-choose'), tr('Choisir le site'), onSite),
          TextButton(key: const Key('sos-cancel'), onPressed: onCancel, style: TextButton.styleFrom(foregroundColor: Colors.white), child: Text(tr('Annuler le SOS'))),
        ]),
      ),
    );
  }

  Widget _button(Key key, String label, VoidCallback onTap) => FilledButton(
        key: key,
        onPressed: onTap,
        style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: emergencyRed),
        child: Text(label),
      );
}

/// Numéros à appeler : celui du site d'abord, puis les secours nationaux.
class CallGroup extends StatelessWidget {
  const CallGroup({super.key, this.sitePhone = '', this.first = false});

  final String sitePhone;

  /// Appeler est la première chose à faire : le SOS n'est pas parti.
  final bool first;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 4, bottom: 10),
          child: SectionTitle(first ? tr('Appelez maintenant') : tr('Appeler')),
        ),
        AppGroup(children: [
          for (final n in [
            if (sitePhone.isNotEmpty) (number: sitePhone, label: tr('Poste d’urgence du site'), icon: Icons.apartment_rounded),
            for (final x in nationalNumbers) (number: x.number, label: tr(x.label), icon: x.icon),
          ])
            CallRow(key: Key('call-${n.number}'), number: n.number, label: n.label, icon: n.icon),
        ]),
      ]);
}

/// Un numéro ; si le téléphone ne peut pas appeler (tablette), il reste lisible.
class CallRow extends StatelessWidget {
  const CallRow({super.key, required this.number, required this.label, required this.icon});

  final String number, label;
  final IconData icon;

  @override
  Widget build(BuildContext context) => AppRow(
        icon: icon,
        color: emergencyRed,
        title: label,
        trailing: Text(number, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: SafeLensColors.readable(emergencyRed))),
        onTap: () async {
          HapticFeedback.mediumImpact();
          if (!await Device.call(number) && context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Composez le {0}', [number]))));
          }
        },
      );
}

/// Bouton à maintenir deux secondes : un appui par erreur ne prévient personne.
class HoldButton extends StatefulWidget {
  const HoldButton({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<HoldButton> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 2), reverseDuration: const Duration(milliseconds: 250));
  int _ticks = 0;

  @override
  void initState() {
    super.initState();
    _c
      ..addListener(() {
        // Une vibration par quart : on sait que ça avance sans regarder.
        final n = (_c.value * 4).floor();
        if (_c.status == AnimationStatus.forward && n > _ticks) HapticFeedback.mediumImpact();
        _ticks = n;
      })
      ..addStatusListener((s) => s == AnimationStatus.completed ? widget.onDone() : null);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _down() {
    HapticFeedback.selectionClick();
    _c.forward(from: 0);
  }

  void _up() {
    if (!_c.isCompleted) _c.reverse();
  }

  /// Lecteur d'écran : maintenir n'est pas possible, une question remplace le geste.
  Future<void> _ask() async {
    if (await confirmDialog(context, title: tr('Envoyer un SOS ?'), text: tr('Tout le site reçoit votre position.'), action: tr('Envoyer'), danger: true)) widget.onDone();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: tr('Envoyer un SOS'),
        onTap: _ask,
        excludeSemantics: true,
        // Listener : un gant qui glisse un peu ou la liste qui défile n'interrompent pas l'appui.
        child: Listener(
          onPointerDown: (_) => _down(),
          onPointerUp: (_) => _up(),
          onPointerCancel: (_) => _up(),
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) => SizedBox.square(
              dimension: 220,
              child: Stack(alignment: Alignment.center, children: [
                SizedBox.square(
                  dimension: 214,
                  child: CircularProgressIndicator(value: _c.value, strokeWidth: 10, strokeCap: StrokeCap.round, color: emergencyRed, backgroundColor: emergencyRed.withValues(alpha: SafeLensColors.dark ? 0.3 : 0.16)),
                ),
                Transform.scale(
                  scale: 1 - 0.05 * _c.value,
                  child: Container(
                    width: 178,
                    height: 178,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFD92D45), Color(0xFFB4162F)])),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Text('SOS', style: TextStyle(color: Colors.white, fontSize: 52, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: 1)),
                      Text(_c.isAnimating && _c.status == AnimationStatus.forward ? tr('Ne lâchez pas…') : tr('Maintenir 2 s'), style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        ),
      );
}
