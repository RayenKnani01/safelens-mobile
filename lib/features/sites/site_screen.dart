import 'package:flutter/material.dart';

import '../../core/adaptive.dart';
import '../../core/i18n.dart';
import '../../core/live.dart';
import '../../core/icons.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../actions/actions_screen.dart' show formatDay;
import '../auth/user.dart';
import '../emergency/emergency.dart' show emergencyRed;
import '../emergency/sos_screen.dart' show CallRow;
import '../incidents/incident_detail_screen.dart';
import '../incidents/incidents_repository.dart';
import '../incidents/widgets/badges.dart';
import '../permits/permit.dart';
import '../permits/permit_detail_screen.dart';
import '../ppe/ppe.dart' show ppeLabel;
import '../weather/weather_widgets.dart' show LevelChip;
import 'site.dart';
import 'site_board.dart';
import 'site_picker_screen.dart';
import 'site_plan.dart';

/// Un site en une page : ce qui ne va pas d'abord, puis les secours, le travail en cours et les gens.
class SiteScreen extends StatefulWidget {
  const SiteScreen({super.key, required this.repository, required this.incidents, this.user, this.siteId, this.onEmergency, this.onWeather, this.showMap = true});

  final SiteBoardRepository repository;
  final IncidentsRepository incidents;
  final User? user;
  final String? siteId;
  final ValueChanged<String>? onEmergency, onWeather;
  final bool showMap;

  @override
  State<SiteScreen> createState() => _SiteScreenState();
}

class _SiteScreenState extends State<SiteScreen> with LiveScreen {
  @override
  Live get live => widget.repository.api.live;
  @override
  Set<String> get liveTopics => const {'sites'};
  @override
  void onLive() => _load();

  late final _sites = SitesRepository(widget.repository.api);
  late final Set<String> _mine = widget.user?.siteIds ?? const {};
  late String? _id = widget.siteId ?? _mine.firstOrNull;
  List<Site> _all = const [];
  SiteBoard? _board;
  DateTime? _stale;
  String? _error;

  /// Un inspecteur ne voit que ses sites ; l'encadrement les voit tous.
  bool get _everywhere => widget.user?.role != Role.inspector;

  @override
  void initState() {
    super.initState();
    _load();
    _sites.list().then((l) => mounted ? setState(() => _all = l) : null, onError: (_) {});
  }

  Future<void> _load() async {
    final id = _id;
    if (id == null) return;
    try {
      final b = await widget.repository.board(id), stale = await widget.repository.staleSince(id);
      if (!mounted || _id != id) return;
      setState(() {
        _board = b;
        _stale = stale;
        _error = null;
      });
    } catch (e) {
      if (mounted && _id == id) setState(() => _error = errorText(e));
    }
  }

  void _show(String id) {
    if (id == _id) return;
    setState(() {
      _id = id;
      _board = null;
      _error = null;
    });
    _load();
  }

  Future<void> _pick() async {
    final s = await Navigator.push<Site>(context, appRoute((_) => SitePickerScreen(repository: _sites, selectedId: _id, mine: _mine, showMap: widget.showMap)));
    if (s != null && mounted) _show(s.id);
  }

  Future<void> _open(Widget screen) async {
    await Navigator.push(context, appRoute<void>((_) => screen));
    if (mounted) await _load();
  }

  Future<void> _openPlan(SiteBoard b) => _open(PlanScreen(repository: widget.repository, siteId: b.site.id, plan: b.plan));

  @override
  Widget build(BuildContext context) {
    final b = _board;
    final tabs = [for (final s in _all) if (_mine.contains(s.id) || s.id == _id) s];
    return Scaffold(
      body: RefreshIndicator.adaptive(
        onRefresh: _load,
        color: SafeLensColors.orange,
        edgeOffset: 160,
        child: CustomScrollView(slivers: [
          PhotoAppBar(
            title: b?.site.name ?? _all.where((s) => s.id == _id).firstOrNull?.name ?? tr('Sites'),
            subtitle: b == null ? null : [b.site.kind.label, b.site.location].whereType<String>().join(' · '),
            photo: Photos.platform,
          ),
          if (tabs.length > 1 || _everywhere)
            SliverToBoxAdapter(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 10, 8, 0),
                child: Row(children: [
                  for (final s in tabs)
                    Padding(padding: const EdgeInsetsDirectional.only(end: 8), child: ChoiceChip(key: Key('tab-${s.id}'), label: Text(s.name), selected: s.id == _id, showCheckmark: false, onSelected: (_) => _show(s.id))),
                  if (_everywhere) ActionChip(key: const Key('other-sites'), label: Text(tr('Autres sites')), onPressed: _pick),
                ]),
              ),
            ),
          if (_id == null)
            SliverToBoxAdapter(
              child: _everywhere
                  ? EmptyState(icon: Icons.map_outlined, text: tr('Choisissez un site pour voir ce qui s’y passe.'), photo: Photos.platform, action: tr('Choisir le site'), onAction: _pick)
                  : EmptyState(icon: Icons.map_outlined, text: tr('Vous n’êtes affecté à aucun site. L’administrateur s’en occupe sur le site web.'), photo: Photos.platform),
            )
          else if (b == null && _error != null)
            SliverToBoxAdapter(child: EmptyState(icon: Icons.wifi_off_rounded, text: _error!, photo: Photos.platform, action: tr('Réessayer'), onAction: _load))
          else if (b == null)
            const SliverToBoxAdapter(child: SkeletonList(count: 5, height: 100))
          else
            SliverPadding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 36), sliver: SliverList.list(children: _content(b))),
        ]),
      ),
    );
  }

  List<Widget> _content(SiteBoard b) {
    final s = b.site, score = b.score;
    const gap = SizedBox(height: 12);
    return [
      if (_stale != null) ...[_Strip(Icons.wifi_off_rounded, tr('Hors ligne : informations du {0}.', ['${dayText(_stale!)}, ${hourText(_stale!)}'])), gap],
      if (b.closed) ...[_Strip(Icons.block_rounded, tr('Site fermé : voici son historique et ce qui reste à finir.')), gap],
      if (b.emergencyId != null) ...[
        AppGroup(children: [AppRow(key: const Key('site-emergency'), icon: Icons.campaign_rounded, color: emergencyRed, title: tr('Une alerte est en cours sur ce site'), subtitle: tr('Touchez pour répondre à l’appel'), onTap: widget.onEmergency == null ? null : () => widget.onEmergency!(b.emergencyId!))]),
        gap,
      ],
      _Figures([
        (value: '${b.incidentsOpen}', label: tr('Incidents ouverts'), hint: b.incidentsCritical > 0 ? tr('dont {0} critique(s)', [b.incidentsCritical]) : null, color: b.incidentsCritical > 0 ? SafeLensColors.red : SafeLensColors.orange),
        if (b.leads) (value: '${b.actionsLate}', label: tr('Actions en retard'), hint: tr('{0} à faire', [b.actionsOpen]), color: b.actionsLate > 0 ? SafeLensColors.red : SafeLensColors.teal),
        (value: '${b.permitsActive}', label: tr('Permis en cours'), hint: b.permitsOverdue > 0 ? tr('{0} zone(s) à rendre', [b.permitsOverdue]) : b.permitsWaiting > 0 ? tr('{0} à signer', [b.permitsWaiting]) : null, color: b.permitsOverdue > 0 ? SafeLensColors.red : SafeLensColors.brandPetrol),
      ]),
      if (score != null) ...[gap, _ScoreCard(score)],
      const SizedBox(height: 20),
      SectionTitle(tr('En cas d’urgence')),
      const SizedBox(height: 10),
      AppGroup(children: [
        AppRow(icon: Icons.groups_rounded, color: const Color(0xFF34A853), title: s.assemblyPoint.isEmpty ? tr('Pas encore indiqué') : s.assemblyPoint, subtitle: tr('Point de rassemblement')),
        if (s.emergencyPhone.isNotEmpty) CallRow(number: s.emergencyPhone, label: tr('Poste d’urgence du site'), icon: Icons.call_rounded),
        if (b.plan != null) AppRow(key: const Key('open-plan'), icon: Icons.map_rounded, color: SafeLensColors.brandPetrol, title: tr('Plan du site'), subtitle: tr('Zones, issues et secours'), onTap: () => _openPlan(b)),
      ]),
      if (b.plan != null) ...[gap, PlanPreview(repository: widget.repository, plan: b.plan!, onTap: () => _openPlan(b))],
      if (b.temp != null && !b.closed) ...[
        gap,
        AppGroup(children: [
          AppRow(
            key: const Key('site-weather'),
            icon: Icons.wb_sunny_rounded,
            color: SafeLensColors.sky,
            title: tr('Météo : {0} °C', [b.temp]),
            trailing: b.weatherLevel > 0 ? LevelChip(b.weatherLevel) : null,
            onTap: widget.onWeather == null ? null : () => widget.onWeather!(s.id),
          ),
        ]),
      ],
      ..._list(tr('Incidents ouverts'), tr('Aucun incident ouvert.'), [
        for (final i in b.incidents)
          AppRow(
            key: Key('incident-${i.id}'),
            title: i.title.isEmpty ? i.reference : i.title,
            subtitle: i.where.isEmpty ? i.reference : i.where,
            trailing: SeverityChip(i.severity),
            onTap: () => _open(IncidentDetailScreen(repository: widget.incidents, incidentId: i.id)),
          ),
      ]),
      if (b.leads)
        ..._list(tr('Actions à faire'), null, [
          for (final a in b.actions)
            AppRow(title: a.title, subtitle: [if (a.assignee != null) a.assignee!, a.late ? tr('en retard depuis le {0}', [formatDay(a.due)]) : tr('avant le {0}', [formatDay(a.due)])].join(' · '), onTap: () => _open(IncidentDetailScreen(repository: widget.incidents, incidentId: a.incidentId))),
        ]),
      ..._list(tr('Permis de travail'), null, [
        for (final p in b.permits)
          AppRow(
            title: p.title,
            subtitle: [if (p.where.isNotEmpty) p.where, spanText(p.from, p.to), p.overdue ? tr('Zone à rendre') : PermitStatusX.parse(p.status).label].join(' · '),
            onTap: () => _open(PermitDetailScreen(repository: PermitsRepository(widget.repository.api), permitId: p.id)),
          ),
      ]),
      ..._list(tr('Inspections à faire'), null, [
        for (final i in b.inspections) AppRow(title: i.title, subtitle: [if (i.assignee != null) i.assignee!, i.late ? tr('en retard depuis le {0}', [formatDay(i.due)]) : tr('avant le {0}', [formatDay(i.due)])].join(' · ')),
      ]),
      if (b.byZone.isNotEmpty) ...[const SizedBox(height: 24), SectionTitle(tr('Zones')), const SizedBox(height: 10), _Zones(b.byZone)],
      ..._list(tr('EPI à commander'), null, [
        for (final p in b.ppeLow) AppRow(title: [ppeLabel(p.item), if (p.size.isNotEmpty) p.size].join(' · '), value: tr('reste {0}', [p.quantity])),
      ]),
      ..._list(tr('Responsables'), tr('Aucun responsable affecté à ce site.'), [for (final p in b.inCharge) AppRow(icon: Icons.person_rounded, color: SafeLensColors.brandPetrol, title: p.name, subtitle: p.role.label)]),
      ..._list(tr('Équipe'), null, [for (final p in b.team) AppRow(icon: Icons.person_rounded, color: const Color(0xFF8E8E93), title: p.name, subtitle: p.role.label)]),
    ];
  }

  /// Une rubrique vide ne s'affiche que si « rien » est une bonne ou une mauvaise nouvelle.
  List<Widget> _list(String title, String? empty, List<Widget> rows) => rows.isEmpty && empty == null
      ? const []
      : [
          const SizedBox(height: 24),
          SectionTitle(title),
          const SizedBox(height: 10),
          if (rows.isEmpty) AppCard(child: Text(empty!, style: TextStyle(color: SafeLensColors.muted))) else AppGroup(inset: 16, children: rows),
        ];
}

class _Strip extends StatelessWidget {
  const _Strip(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: SafeLensColors.softAmber, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [AppIcon(icon, size: 20, color: SafeLensColors.onAmber), const SizedBox(width: 12), Expanded(child: Text(text, style: TextStyle(color: SafeLensColors.onAmber, fontWeight: FontWeight.w600, height: 1.3)))]),
      );
}

typedef _Fig = ({String value, String label, String? hint, Color color});

class _Figures extends StatelessWidget {
  const _Figures(this.items);
  final List<_Fig> items;

  @override
  Widget build(BuildContext context) => AppCard(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final f in items)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: Column(children: [
                  Text(f.value, style: TextStyle(fontSize: 30, height: 1.1, fontWeight: FontWeight.w700, color: SafeLensColors.readable(f.color))),
                  const SizedBox(height: 3),
                  Text(f.label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, height: 1.25, fontWeight: FontWeight.w600)),
                  if (f.hint != null) Text(f.hint!, textAlign: TextAlign.center, style: TextStyle(color: SafeLensColors.muted, fontSize: 12, height: 1.35)),
                ]),
              ),
            ),
        ]),
      );
}

/// Note du mois, ce qui enlève des points, et les six derniers mois.
class _ScoreCard extends StatelessWidget {
  const _ScoreCard(this.s);
  final SiteScore s;

  @override
  Widget build(BuildContext context) {
    final level = s.level;
    final known = [for (final m in s.trend) if (m.score != null) m];
    return AppCard(
      key: const Key('site-score'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(tr('Note de sécurité'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
          if (level != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(color: level.back, borderRadius: BorderRadius.circular(999)),
              child: Text(level.label, style: TextStyle(color: SafeLensColors.readable(level.tone, on: level.back), fontWeight: FontWeight.w700, fontSize: 13)),
            ),
        ]),
        const SizedBox(height: 6),
        if (s.score == null)
          Text(tr('Pas encore de note : rien ne s’est passé ce mois-ci.'), style: TextStyle(color: SafeLensColors.muted, height: 1.35))
        else
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text.rich(TextSpan(children: [TextSpan(text: '${s.score}', style: const TextStyle(fontSize: 44, height: 1.1, fontWeight: FontWeight.w700)), TextSpan(text: ' /100', style: TextStyle(fontSize: 16, color: SafeLensColors.muted))])),
            const Spacer(),
            if (known.length > 1)
              Semantics(
                label: [for (final m in known) '${m.label} : ${m.score}'].join(', '),
                child: SizedBox(
                  height: 56,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    for (final m in s.trend)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Container(
                          width: 13,
                          height: m.score == null ? 3 : 6 + m.score! * 0.5,
                          decoration: BoxDecoration(color: m.level?.tone ?? SafeLensColors.line, borderRadius: BorderRadius.circular(4)),
                        ),
                      ),
                  ]),
                ),
              ),
          ]),
        for (final r in s.reasons) Padding(padding: const EdgeInsets.only(top: 6), child: Text(r, style: const TextStyle(height: 1.35))),
        const SizedBox(height: 8),
        Text(tr('Signaler un petit problème n’enlève jamais de points. Mois en cours, note provisoire.'), style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5, height: 1.4)),
      ]),
    );
  }
}

/// Signalements par zone sur douze mois, de la plus touchée à la moins touchée.
class _Zones extends StatelessWidget {
  const _Zones(this.zones);
  final List<({String name, int total, int open, int serious})> zones;

  @override
  Widget build(BuildContext context) {
    final max = zones.fold(1, (m, z) => z.total > m ? z.total : m);
    return AppGroup(inset: 16, footer: tr('Signalements des douze derniers mois.'), children: [
      for (final z in zones)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(z.name, style: const TextStyle(fontSize: 16))),
              const SizedBox(width: 8),
              Text(z.total == 0 ? tr('Aucun') : z.open > 0 ? tr('{0}, dont {1} ouvert(s)', [z.total, z.open]) : '${z.total}', style: TextStyle(color: SafeLensColors.muted, fontSize: 13.5)),
            ]),
            if (z.total > 0) ...[
              const SizedBox(height: 7),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(value: z.total / max, minHeight: 6, backgroundColor: SafeLensColors.line, color: z.serious > 0 ? SafeLensColors.orange : SafeLensColors.petrol),
              ),
            ],
          ]),
        ),
    ]);
  }
}
