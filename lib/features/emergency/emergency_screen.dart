import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../../core/adaptive.dart';
import '../../core/device.dart';
import '../../core/forms.dart';
import '../../core/i18n.dart';
import '../../core/icons.dart';
import '../../core/motion.dart';
import '../../core/sheets.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../auth/user.dart';
import '../notifications/app_notification.dart' show timeAgo;
import '../sites/site_board.dart';
import '../sites/site_plan.dart';
import 'emergency.dart';
import 'evacuation_alert.dart';
import 'sos_screen.dart' show CallGroup, CallRow;

/// Une alerte en direct : ma réponse d'abord, puis où aider, puis l'appel.
class EmergencyScreen extends StatefulWidget {
  const EmergencyScreen({super.key, required this.center, required this.id, this.preview, this.user, this.alarm = false, this.locate = locateMe, this.showMap = true, this.pollEvery = const Duration(seconds: 5)});

  final EmergencyCenter center;
  final String id;
  final Emergency? preview;
  final User? user;

  /// Ouvert de lui-même par une évacuation : l'alarme sonne et le plan montre les issues.
  final bool alarm;
  final Locate locate;
  final bool showMap;
  final Duration pollEvery;

  @override
  State<EmergencyScreen> createState() => _EmergencyScreenState();
}

class _EmergencyScreenState extends State<EmergencyScreen> with FormRunner {
  late Emergency? _e = widget.preview;
  String? _loadError;
  Timer? _timer, _gpsTimer;
  StreamSubscription<Fix>? _gps;
  Fix? _me;
  bool _changing = false;
  late bool _alarm = widget.alarm;

  /// Plan du site : déjà sur le téléphone si c'est un de mes sites.
  late final _boards = SiteBoardRepository(widget.center.repository.api);
  SitePlan? _plan;
  bool _planAsked = false;

  EmergencyRepository get _repo => widget.center.repository;

  @override
  void initState() {
    super.initState();
    widget.center.open.add(widget.id);
    if (_e != null) _findPlan(_e!.siteId);
    _load();
    _timer = Timer.periodic(widget.pollEvery, (_) => _load());
    _measure();
    _gpsTimer = Timer.periodic(const Duration(seconds: 45), (_) => _e?.active == true ? _measure() : null);
  }

  @override
  void dispose() {
    widget.center.open.remove(widget.id);
    _timer?.cancel();
    _gpsTimer?.cancel();
    _gps?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (_e?.active == false) return _timer?.cancel();
    try {
      final unsent = widget.center.unsent(widget.id);
      if (unsent != null) await widget.center.answer(widget.id, unsent, fix: _me);
      _show(await _repo.get(widget.id));
    } catch (e) {
      if (mounted) setState(() => _loadError = errorText(e));
    }
  }

  void _show(Emergency e) {
    if (!mounted) return;
    _findPlan(e.siteId);
    if (_e?.active == true && !e.active) {
      HapticFeedback.mediumImpact();
      widget.center.refresh();
    }
    final was = _e;
    // Un SOS devient une évacuation, ou les issues changent, pendant que l'écran est ouvert.
    if (e.ringsFor(widget.user?.id) && widget.center.unsent(e.id) == null && (was == null || !was.evacuate || !e.sameExits(was))) _alarm = true;
    if (!e.ringsFor(widget.user?.id)) _alarm = false;
    setState(() {
      _e = e;
      _loadError = null;
    });
  }

  void _findPlan(String siteId) {
    if (_planAsked || siteId.isEmpty) return;
    _planAsked = true;
    _boards.plan(siteId).then((p) => mounted && p != null ? setState(() => _plan = p) : null, onError: (_) => _planAsked = false);
  }

  Future<void> _openPlan() => Navigator.push(context, appRoute<void>((_) => PlanScreen(repository: _boards, siteId: _plan!.siteId, plan: _plan, avoids: _e!.avoids, only: _plan!.markers.any((m) => m.kind == MarkerKind.assembly) ? MarkerKind.assembly : null)));

  Future<void> _exits() async {
    final next = await openSheet<Emergency>(context, ExitsSheet(boards: _boards, plan: _plan!, emergency: _e!, onSend: (l) => _repo.exits(widget.id, l)));
    if (next != null) _show(next);
  }

  /// Ma position sert à dire à quelle distance est la personne ; elle n'est envoyée que si j'ai besoin d'aide.
  void _measure() {
    _gps?.cancel();
    _gps = widget.locate(ask: false).listen((f) {
      if (!mounted) return;
      setState(() => _me = f);
      if (_e?.active == true && _e?.mine == PersonStatus.help) _repo.position(widget.id, f).then(_show, onError: (_) {});
    });
  }

  Future<void> _answer(PersonStatus s) => run(() async {
        HapticFeedback.mediumImpact();
        _changing = _alarm = false;
        final e = await widget.center.answer(widget.id, s, fix: s == PersonStatus.away ? null : _me);
        if (e != null) _show(e);
      });

  Future<void> _mark(RollCallPerson p) async {
    final s = await chooseAction<PersonStatus>(context, title: p.name, [
      (value: PersonStatus.safe, label: tr('En sécurité : je l’ai vu ou joint'), icon: Icons.check_rounded),
      (value: PersonStatus.help, label: tr('Besoin d’aide'), icon: Icons.priority_high_rounded),
      (value: PersonStatus.away, label: tr('Pas sur le site'), icon: Icons.logout_rounded),
    ]);
    if (s != null && mounted) await run(() async => _show(await _repo.answerFor(widget.id, p.id, s)));
  }

  Future<void> _remind() => run(() async {
        final e = await _repo.remind(widget.id);
        _show(e);
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Nouvel appel envoyé'))));
      });

  Future<void> _describe() async {
    final e = _e!;
    var kind = e.kind;
    final next = await askText<Emergency>(
      context,
      title: tr('Quel est le danger ?'),
      hint: tr('Tout le site le reçoit.'),
      label: tr('Précision'),
      action: tr('Envoyer'),
      before: StatefulBuilder(
        builder: (_, set) => Wrap(spacing: 8, runSpacing: 4, children: [
          for (final k in EmergencyKind.values.skip(1))
            ChoiceChip(key: Key('kind-${k.name}'), avatar: AppIcon(k.icon, size: 18, color: SafeLensColors.ink), label: Text(k.label), selected: kind == k, onSelected: (_) => set(() => kind = k)),
        ]),
      ),
      onSend: (t) => _repo.details(widget.id, kind: kind, message: t.isEmpty ? null : t),
    );
    if (next != null) _show(next);
  }

  Future<void> _falseAlarm() async {
    if (!await confirmDialog(context, title: tr('Fausse alerte ?'), text: tr('L’alerte s’arrête pour tout le monde.'), action: tr('Fausse alerte'))) return;
    await run(() async => _show(await _repo.close(widget.id, falseAlarm: true)));
  }

  Future<void> _close() async {
    final e = _e!;
    final open = e.counts[PersonStatus.waiting]! + e.counts[PersonStatus.help]!;
    final next = await askText<Emergency>(
      context,
      title: e.drill ? tr('Terminer l’exercice') : tr('Terminer l’alerte'),
      hint: open == 0 ? tr('Tout le monde a répondu et personne n’attend d’aide.') : tr('{0} personne(s) sans réponse ou en attente d’aide. Expliquez pourquoi vous terminez.', [open]),
      label: tr('Bilan'),
      required: open > 0,
      danger: open > 0,
      action: tr('Terminer'),
      onSend: (t) => _repo.close(widget.id, falseAlarm: false, comment: t),
    );
    if (next != null) _show(next);
  }

  Future<void> _directions(Fix f) => Device.openLink('https://www.google.com/maps/dir/?api=1&destination=${f.lat},${f.lng}&travelmode=walking');

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: widget.center, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final e = _e;
    if (e == null) {
      return Scaffold(
        appBar: TopBar(title: tr('Urgence')),
        body: _loadError == null ? const SkeletonList() : EmptyState(icon: Icons.wifi_off_rounded, text: _loadError!, photo: Photos.platform, action: tr('Réessayer'), onAction: _load),
      );
    }
    if (_alarm && e.active) {
      return EvacuationAlert(emergency: e, plan: _plan, boards: _boards, busy: busy, error: error, onAnswer: _answer, onDetails: () => setState(() => _alarm = false));
    }
    final places = [
      if (e.position != null) (fix: e.position!, name: e.startedBy ?? '', me: e.startedById == widget.user?.id),
      for (final p in e.people)
        if (p.position != null && p.status == PersonStatus.help && p.id != e.startedById) (fix: p.position!, name: p.name, me: p.id == widget.user?.id),
    ];
    final unsent = widget.center.unsent(e.id);
    final mine = unsent ?? e.mine;
    final starter = e.sos && e.startedById == widget.user?.id;
    return Scaffold(
      appBar: TopBar(title: e.title, color: e.tone),
      body: ListView(padding: EdgeInsets.zero, children: [
        _Header(emergency: e),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 36),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_loadError != null && e.active) ...[
              _Strip(icon: Icons.wifi_off_rounded, text: tr('Pas de réseau : ces informations peuvent dater.')),
              const SizedBox(height: 12),
            ],
            if (e.active) ...[
              if (unsent != null) ...[
                _Strip(key: const Key('answer-unsent'), icon: Icons.cloud_upload_outlined, text: tr('Votre réponse n’est pas encore partie. Nouvel essai toutes les 5 secondes.')),
                const SizedBox(height: 12),
              ],
              if ((mine == null || mine == PersonStatus.waiting || _changing) && (mine != null || !e.lead))
                _Ask(busy: busy, onAnswer: _answer)
              else if (mine != null)
                _Mine(status: mine, starter: starter, told: e.total - 1, onChange: () => setState(() => _changing = true)),
              if (starter && !e.drill) ...[
                const SizedBox(height: 12),
                AppGroup(children: [
                  AppRow(key: const Key('describe'), icon: e.kind.icon, color: emergencyRed, title: e.kind == EmergencyKind.unknown ? tr('Dire quel est le danger') : e.kind.label, onTap: _describe),
                  if (e.falseAlarm) AppRow(key: const Key('false-alarm'), icon: Icons.replay_rounded, color: const Color(0xFF8E8E93), title: tr('C’est une fausse alerte'), onTap: _falseAlarm),
                ]),
              ],
              FormError(error),
              const SizedBox(height: 12),
            ],
            if (e.active && (e.assemblyPoint.isNotEmpty || e.phone.isNotEmpty || _plan != null)) ...[
              AppGroup(children: [
                if (e.assemblyPoint.isNotEmpty) AppRow(icon: Icons.groups_rounded, color: const Color(0xFF34A853), title: e.assemblyPoint, subtitle: tr('Point de rassemblement')),
                if (_plan != null) AppRow(key: const Key('emergency-plan'), icon: Icons.map_rounded, color: SafeLensColors.brandPetrol, title: tr('Plan du site'), subtitle: tr('Zones, issues et secours'), onTap: _openPlan),
                if (e.evacuate && e.lead && (_plan?.exits.length ?? 0) > 1)
                  AppRow(key: const Key('edit-exits'), icon: Icons.block_rounded, color: emergencyRed, title: tr('Issues à éviter'), subtitle: e.avoid.isEmpty ? tr('Toutes les issues sont ouvertes') : e.avoid.map((a) => a.label.isEmpty ? tr('Issue de secours') : a.label).join(', '), onTap: _exits)
                else if (e.avoid.isNotEmpty)
                  AppRow(icon: Icons.block_rounded, color: emergencyRed, title: tr('N’utilisez pas : {0}', [e.avoid.map((a) => a.label.isEmpty ? tr('l’issue barrée') : a.label).join(', ')])),
                if (e.phone.isNotEmpty) CallRow(key: const Key('call-site'), number: e.phone, label: tr('Poste d’urgence du site'), icon: Icons.call_rounded),
              ]),
              const SizedBox(height: 12),
            ],
            if (!e.active) ...[_Result(emergency: e), const SizedBox(height: 12)],
            if (places.isNotEmpty) ...[
              _Places(places: places, me: _me, showMap: widget.showMap, onDirections: e.active ? _directions : null),
              const SizedBox(height: 12),
            ],
            _RollCall(emergency: e, onTap: e.lead ? _mark : null),
            if (e.active && !e.drill) ...[const SizedBox(height: 24), CallGroup(sitePhone: e.phone)],
          ]),
        ),
      ]),
      // Le responsable garde ses deux commandes sous le pouce, même avec une longue liste.
      bottomNavigationBar: !e.lead
          ? null
          : BottomActions(
              bar: BoxDecoration(color: SafeLensColors.card, border: Border(top: BorderSide(color: SafeLensColors.line, width: 0.6))),
              child: SafeArea(
                minimum: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Row(children: [
                  if (e.counts[PersonStatus.waiting]! > 0) ...[
                    Expanded(
                      child: OutlinedButton(
                        key: const Key('remind'),
                        onPressed: busy ? null : _remind,
                        style: OutlinedButton.styleFrom(minimumSize: Size.fromHeight(isIos ? 52 : 56), padding: const EdgeInsets.symmetric(horizontal: 8)),
                        child: Text(tr('Rappeler ({0} sans réponse)', [e.counts[PersonStatus.waiting]]), textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w600)),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(child: GradientButton(key: const Key('close-emergency'), label: tr('Terminer'), icon: Icons.stop_rounded, onPressed: busy ? null : _close)),
                ]),
              ),
            ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.emergency});

  final Emergency emergency;

  @override
  Widget build(BuildContext context) {
    final e = emergency;
    const text = TextStyle(color: Colors.white, fontSize: 16, height: 1.35);
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 22),
      decoration: BoxDecoration(color: e.tone, borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(e.siteName, style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w700, height: 1.15)),
        const SizedBox(height: 6),
        Text(
          [
            if (e.startedBy != null) e.sos ? tr(e.active ? '{0} a besoin d’aide' : '{0} a demandé de l’aide', [e.startedBy]) : tr(e.auto ? 'Lancée automatiquement après le rapport de {0}' : 'Lancé par {0}', [e.startedBy]),
            timeAgo(e.startedAt),
          ].join(' · '),
          style: text,
        ),
        if (e.drill && e.active) Padding(padding: const EdgeInsets.only(top: 6), child: Text(tr('Ceci est un exercice : répondez comme pour une vraie alerte.'), style: text)),
        if (e.kind != EmergencyKind.unknown || e.message.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(12)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              AppIcon(e.kind.icon, color: Colors.white, size: 20),
              const SizedBox(width: 8),
              Flexible(child: Text([if (e.kind != EmergencyKind.unknown) e.kind.label, if (e.message.isNotEmpty) e.message].join(' · '), style: text.copyWith(fontWeight: FontWeight.w600))),
            ]),
          ),
        ],
      ]),
    );
  }
}

/// Trois réponses en grand : utilisables avec des gants, sans lire longtemps.
class _Ask extends StatelessWidget {
  const _Ask({required this.busy, required this.onAnswer});

  final bool busy;
  final ValueChanged<PersonStatus> onAnswer;

  @override
  Widget build(BuildContext context) {
    Widget big(PersonStatus s, String label, Color color) =>
        Padding(padding: const EdgeInsets.only(bottom: 10), child: AnswerButton(s, key: Key('answer-${s.name}'), label: label, color: color, onTap: busy ? null : () => onAnswer(s)));
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('Êtes-vous en sécurité ?'), style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700)),
        const SizedBox(height: 14),
        big(PersonStatus.safe, tr('Je suis en sécurité'), safeGreen),
        big(PersonStatus.help, tr('J’ai besoin d’aide'), emergencyRed),
        Center(child: TextButton(key: const Key('answer-away'), onPressed: busy ? null : () => onAnswer(PersonStatus.away), child: Text(tr('Je ne suis pas sur le site')))),
      ]),
    );
  }
}

class _Mine extends StatelessWidget {
  const _Mine({required this.status, required this.starter, required this.told, required this.onChange});

  final PersonStatus status;
  final bool starter;
  final int told;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) => AppCard(
        key: const Key('my-answer'),
        child: Row(children: [
          StatusBadge(status, size: 44),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                switch (status) {
                  PersonStatus.help => starter ? tr('Votre SOS est parti') : tr('On sait que vous avez besoin d’aide'),
                  PersonStatus.safe => tr('Vous êtes en sécurité'),
                  _ => tr('Vous n’êtes pas sur le site'),
                },
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                switch (status) {
                  PersonStatus.help => told > 0 ? tr('{0} personne(s) du site prévenues. Votre position est suivie tant que cet écran est ouvert.', [told]) : tr('Les responsables sont prévenus. Appelez aussi les secours.'),
                  PersonStatus.safe => tr('Restez au point de rassemblement jusqu’à la fin de l’alerte.'),
                  _ => tr('Merci, on ne vous cherchera pas.'),
                },
                style: TextStyle(color: SafeLensColors.muted, height: 1.35),
              ),
            ]),
          ),
          TextButton(key: const Key('change-answer'), onPressed: onChange, child: Text(tr('Changer'))),
        ]),
      );
}

typedef _Place = ({Fix fix, String name, bool me});

/// Où sont ceux qui ont besoin d'aide, et à quelle distance.
class _Places extends StatelessWidget {
  const _Places({required this.places, required this.me, required this.showMap, required this.onDirections});

  final List<_Place> places;
  final Fix? me;
  final bool showMap;
  final ValueChanged<Fix>? onDirections;

  String _distance(Fix f) {
    final m = me?.metersTo(f);
    final near = f.accuracy == null ? null : tr('à {0} m près', [f.accuracy!.round()]);
    return [if (m != null) m < 1000 ? tr('à {0} m de vous', [m]) : tr('à {0} km de vous', [(m / 1000).toStringAsFixed(1)]), if (near != null && m == null) near].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    LatLng at(Fix f) => LatLng(f.lat, f.lng);
    return AppGroup(children: [
      SizedBox(
        height: 210,
        child: !showMap
            ? ColoredBox(color: SafeLensColors.softSky, child: Center(child: AppIcon(Icons.place_rounded, size: 40, color: SafeLensColors.readable(SafeLensColors.red, on: SafeLensColors.softSky))))
            : FlutterMap(
                options: MapOptions(initialCenter: at(places.first.fix), initialZoom: 15, maxZoom: 18, interactionOptions: const InteractionOptions(flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag | InteractiveFlag.doubleTapZoom)),
                children: [
                  TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', maxNativeZoom: 19, userAgentPackageName: 'tn.etap.safelens_mobile'),
                  MarkerLayer(markers: [
                    if (me != null) Marker(point: at(me!), width: 22, height: 22, child: const DecoratedBox(decoration: BoxDecoration(color: SafeLensColors.sky, shape: BoxShape.circle, border: Border.fromBorderSide(BorderSide(color: Colors.white, width: 4))))),
                    for (final p in places)
                      Marker(
                        point: at(p.fix),
                        width: 46,
                        height: 46,
                        child: Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: emergencyRed, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)),
                          child: const Text('SOS', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                        ),
                      ),
                  ]),
                  const RichAttributionWidget(alignment: AttributionAlignment.bottomLeft, attributions: [TextSourceAttribution('OpenStreetMap contributors')]),
                ],
              ),
      ),
      for (final p in places)
        AppRow(
          icon: Icons.place_rounded,
          color: emergencyRed,
          title: p.me ? tr('Votre position') : p.name,
          subtitle: p.me ? (p.fix.accuracy == null ? null : tr('à {0} m près', [p.fix.accuracy!.round()])) : (_distance(p.fix).isEmpty ? null : _distance(p.fix)),
          trailing: p.me || onDirections == null ? const SizedBox() : TextButton(onPressed: () => onDirections!(p.fix), child: Text(tr('Y aller'))),
        ),
    ]);
  }
}

class _Result extends StatelessWidget {
  const _Result({required this.emergency});

  final Emergency emergency;

  @override
  Widget build(BuildContext context) {
    final e = emergency;
    return AppCard(
      key: const Key('result'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          switch (e.outcome) {
            'false_alarm' => tr('Fausse alerte'),
            'interrupted' => tr('Exercice arrêté : une vraie alerte a commencé'),
            _ => e.drill ? tr('Exercice terminé') : tr('Alerte terminée'),
          },
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
        ),
        if (e.closedAt != null) Text([if (e.closedBy != null) e.closedBy!, timeAgo(e.closedAt!)].join(' · '), style: TextStyle(color: SafeLensColors.muted, height: 1.5)),
        if (e.comment.isNotEmpty && e.outcome != 'interrupted') Padding(padding: const EdgeInsets.only(top: 8), child: Text(e.comment, style: const TextStyle(height: 1.4))),
      ]),
    );
  }
}

class _RollCall extends StatelessWidget {
  const _RollCall({required this.emergency, this.onTap});

  final Emergency emergency;

  /// Un responsable touche un nom pour répondre à sa place.
  final ValueChanged<RollCallPerson>? onTap;

  @override
  Widget build(BuildContext context) {
    final e = emergency;
    if (e.total == 0) {
      return AppCard(child: Text(tr('Personne n’est affecté à ce site : l’appel est vide. L’administrateur affecte les sites dans « Comptes ».'), style: TextStyle(color: SafeLensColors.muted, height: 1.4)));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppCard(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            e.completeAfter != null ? tr('Tout le monde a répondu en {0}', [spentText(e.completeAfter!)]) : tr('{0} sur {1} ont répondu', [e.answered, e.total]),
            key: const Key('answered'),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 10,
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final s in PersonStatus.values)
                  if (e.counts[s]! > 0) Expanded(flex: e.counts[s]!, child: ColoredBox(color: s == PersonStatus.waiting ? SafeLensColors.line : s.color)),
              ]),
            ),
          ),
          const SizedBox(height: 14),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final s in PersonStatus.values)
              Expanded(
                child: Column(children: [
                  Text('${e.counts[s]}', key: Key('count-${s.name}'), style: TextStyle(fontSize: 26, height: 1.1, fontWeight: FontWeight.w700, color: e.counts[s] == 0 ? SafeLensColors.hint : SafeLensColors.readable(s.color))),
                  const SizedBox(height: 2),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Text(s.label, textAlign: TextAlign.center, maxLines: 2, style: TextStyle(color: SafeLensColors.muted, fontSize: 12, height: 1.2)),
                  ),
                ]),
              ),
          ]),
        ]),
      ),
      if (e.people.isNotEmpty) ...[
        const SizedBox(height: 12),
        AppGroup(
          inset: 62,
          footer: onTap == null ? null : tr('Touchez un nom pour répondre à sa place, si vous l’avez vu ou joint.'),
          children: [
            for (final p in e.people)
              InkWell(
                key: Key('person-${p.id}'),
                onTap: onTap == null ? null : () => onTap!(p),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(children: [
                    StatusBadge(p.status),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.name, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600)),
                        Text(
                          [
                            p.status.label,
                            if (p.at != null) timeAgo(p.at!),
                            if (p.by != null && p.by != p.name) tr('répondu par {0}', [p.by]),
                            if (p.note.isNotEmpty) p.note,
                          ].join(' · '),
                          style: TextStyle(color: SafeLensColors.muted, fontSize: 13.5, height: 1.3),
                        ),
                        if (p.status == PersonStatus.waiting && p.reachable == false && e.active)
                          Text(tr('Son téléphone ne sonne pas si DerrickSafe est fermé : appelez-le.'), style: TextStyle(color: SafeLensColors.onAmber, fontSize: 13.5, height: 1.3)),
                      ]),
                    ),
                  ]),
                ),
              ),
          ],
        ),
      ],
    ]);
  }
}

class _Strip extends StatelessWidget {
  const _Strip({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: SafeLensColors.softAmber, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          AppIcon(icon, size: 20, color: SafeLensColors.onAmber),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: TextStyle(color: SafeLensColors.onAmber, fontWeight: FontWeight.w600, height: 1.3))),
        ]),
      );
}

/// Bandeau visible depuis tous les onglets tant qu'une alerte est en cours ou qu'un SOS attend le réseau.
class EmergencyBanner extends StatelessWidget {
  const EmergencyBanner({super.key, required this.center, required this.onSos, required this.onOpen});

  final EmergencyCenter center;
  final VoidCallback onSos;
  final ValueChanged<Emergency> onOpen;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: center,
        builder: (context, _) {
          final e = center.active.firstOrNull;
          if (center.pending != null) return _bar(const Key('banner-pending'), emergencyRed, Icons.wifi_off_rounded, tr('SOS pas encore envoyé'), tr('Touchez pour voir quoi faire'), onSos);
          if (e == null) return const SizedBox.shrink();
          final waiting = e.mine == PersonStatus.waiting;
          return _bar(
            const Key('banner-emergency'),
            e.tone,
            Icons.campaign_rounded,
            '${e.title} · ${e.siteName}',
            waiting ? tr('Répondez à l’appel') : tr('{0} sur {1} ont répondu', [e.answered, e.total]),
            () => onOpen(e),
          );
        },
      );

  Widget _bar(Key key, Color color, IconData icon, String title, String text, VoidCallback onTap) => Semantics(
        button: true,
        child: Pressable(
          key: key,
          scale: 0.98,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(isIos ? 28 : 18), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.28), blurRadius: 20, offset: const Offset(0, 6))]),
            child: Row(children: [
              AppIcon(icon, color: Colors.white, size: 24),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                  Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13.5)),
                ]),
              ),
              const AppIcon(Icons.chevron_right_rounded, color: Colors.white, size: 20),
            ]),
          ),
        ),
      );
}
