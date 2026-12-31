import 'dart:async';

import 'package:flutter/material.dart';
import '../../core/animate.dart';
import '../../core/adaptive.dart';
import '../../core/icons.dart';
import '../../core/live.dart';

import '../../core/i18n.dart';
import '../../core/motion.dart';
import '../../core/sheets.dart';
import '../../core/success.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../auth/user.dart';
import '../sites/site.dart';
import 'ppe.dart';
import 'ppe_request_screen.dart';
import 'ppe_sheets.dart';

String _day(DateTime d) => '${'${d.day}'.padLeft(2, '0')}/${'${d.month}'.padLeft(2, '0')}/${d.year}';

/// Mes EPI ; pour un superviseur ou le HSE, aussi les demandes à servir et les équipements à contrôler.
class PpeScreen extends StatefulWidget {
  const PpeScreen({super.key, required this.repository, required this.user, this.manage = false});

  final PpeRepository repository;
  final User? user;

  /// Ouvre directement la partie « À traiter » (depuis une notification).
  final bool manage;

  @override
  State<PpeScreen> createState() => _PpeScreenState();
}

class _PpeScreenState extends State<PpeScreen> with LiveScreen {
  @override
  Live get live => widget.repository.api.live;
  @override
  Set<String> get liveTopics => const {'ppe'};
  @override
  void onLive() => _load();

  List<PpeIssue>? _mine;
  PpeOverview? _all;
  String? _error;
  String? _busy;
  late bool _manage = widget.manage && _boss;

  bool get _boss => widget.user?.role == Role.supervisor || widget.user?.role == Role.hseManager;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final (mine, all) = await (widget.repository.mine(), _boss ? widget.repository.overview() : Future<PpeOverview?>.value()).wait;
      if (!mounted) return;
      setState(() {
        _mine = mine;
        _all = all;
        _error = null;
      });
    } on ParallelWaitError catch (e) {
      final (a, b) = e.errors as (AsyncError?, AsyncError?);
      if (mounted) setState(() => _error = '${(a ?? b)?.error}');
    }
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _run(String id, Future<void> Function() action) async {
    if (_busy != null) return;
    setState(() => _busy = id);
    try {
      await action();
      await _load();
    } catch (e) {
      if (mounted) _snack(errorText(e));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _ask([PpeIssue? replaces]) async {
    final asked = await Navigator.push<bool>(
      context,
      appRoute<bool>(
        (_) => PpeRequestScreen(
          repository: widget.repository,
          sites: SitesRepository(widget.repository.api),
          mySites: widget.user?.siteIds ?? const {},
          replaces: replaces,
        ),
      ),
    );
    if (asked == true) _load();
  }

  Future<void> _give(PpeIssue r) async {
    final all = _all!;
    final done = await askGive(context, request: r, overview: all, repository: widget.repository);
    if (done == null || !mounted) return;
    await showSuccess(context, title: tr('EPI remis'), subtitle: tr('{0} doit confirmer la réception.', [r.holderName]));
    _load();
  }

  Future<void> _refuse(PpeIssue r) async {
    final done = await askText<PpeIssue>(context,
        title: tr('Refuser la demande'),
        hint: '${r.name} · ${r.holderName}',
        label: tr('Motif'),
        required: true,
        danger: true,
        action: tr('Refuser'),
        onSend: (t) => widget.repository.refuse(r.id, t));
    if (done != null) _load();
  }

  Future<void> _check(PpeUnit u) async {
    final done = await askCheck(context, u, widget.repository);
    if (done == null || !mounted) return;
    _snack(done.state == 'out' ? tr('Équipement hors service') : tr('Contrôle enregistré'));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final mine = _mine;
    final requests = _all?.issues.where((i) => i.requested && managesPpe(widget.user, i.siteId)).toList() ?? const <PpeIssue>[];
    final checks = _all?.units.where((u) => u.toCheck && managesPpe(widget.user, u.siteId)).toList() ?? const <PpeUnit>[];
    final low = _all?.stock.where((s) => s.low && managesPpe(widget.user, s.siteId)).toList() ?? const <PpeStockLine>[];
    final confirm = mine?.where((i) => i.toConfirm).length ?? 0;
    final todo = requests.length + checks.length;
    return Scaffold(
      floatingActionButton: _manage
          ? null
          : FloatingActionButton.extended(key: const Key('ask-ppe'), onPressed: _ask, icon: const AppIcon(Icons.add_rounded), label: Text(tr('Demander un EPI'))),
      body: RefreshIndicator.adaptive(
        onRefresh: _load,
        color: SafeLensColors.orange,
        edgeOffset: 160,
        child: CustomScrollView(slivers: [
          PhotoAppBar(
            title: tr('Mes EPI'),
            subtitle: mine == null
                ? tr('Chargement…')
                : confirm > 0
                    ? tr('{0} à confirmer', [confirm])
                    : tr('{0} à votre nom', [mine.where((i) => i.withMe).length]),
            photo: Photos.rig,
            dust: Dust.none,
          ),
          if (_boss)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              sliver: SliverToBoxAdapter(
                child: AppSegmented<bool>(
                  segments: {false: tr('Mes EPI'), true: todo > 0 ? tr('À traiter ({0})', [todo]) : tr('À traiter')},
                  value: _manage,
                  onChanged: (m) => setState(() => _manage = m),
                ),
              ),
            ),
          if (mine == null)
            SliverToBoxAdapter(
              child: _error == null
                  ? const SkeletonList()
                  : EmptyState(icon: Icons.wifi_off_rounded, text: _error!, photo: Photos.platform, action: tr('Réessayer'), onAction: _load),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
              sliver: SliverList.list(children: _manage ? _toHandle(requests, checks, low) : _myList(mine)),
            ),
        ]),
      ),
    );
  }

  List<Widget> _section(String title, List<Widget> cards) => cards.isEmpty
      ? const []
      : [
          Padding(padding: const EdgeInsets.fromLTRB(4, 18, 4, 10), child: SectionTitle(title, action: '${cards.length}')),
          for (final (n, c) in cards.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: c.animate(delay: (50 * n.clamp(0, 6)).ms).fadeIn(duration: 300.ms).slideY(begin: 0.12, curve: Curves.easeOutCubic),
            ),
        ];

  List<Widget> _myList(List<PpeIssue> mine) {
    final since = DateTime.now().subtract(const Duration(days: 30));
    final refused = mine.where((i) => i.status == 'refused' && (i.endedAt?.isAfter(since) ?? false));
    if (mine.every((i) => !i.withMe && !i.requested) && refused.isEmpty) {
      return [EmptyState(icon: Icons.health_and_safety_rounded, text: tr('Aucun EPI à votre nom.\nDemandez ce qu’il vous faut : le superviseur le prépare.'))];
    }
    return [
      ..._section(tr('À confirmer'), [for (final i in mine.where((i) => i.toConfirm)) _MineCard(issue: i, busy: _busy == i.id, onConfirm: () => _run(i.id, () => widget.repository.confirm(i.id)))]),
      ..._section(tr('Demandes en cours'), [
        for (final i in mine.where((i) => i.requested)) _MineCard(issue: i, busy: _busy == i.id, onCancel: () => _run(i.id, () => widget.repository.cancel(i.id))),
        for (final i in refused) _MineCard(issue: i),
      ]),
      ..._section(tr('Avec moi'), [for (final i in mine.where((i) => i.status == 'held')) _MineCard(issue: i, onReplace: () => _ask(i))]),
    ];
  }

  List<Widget> _toHandle(List<PpeIssue> requests, List<PpeUnit> checks, List<PpeStockLine> low) {
    if (requests.isEmpty && checks.isEmpty && low.isEmpty) return [EmptyState(icon: Icons.task_alt_rounded, text: tr('Rien à traiter. Tout est à jour.'))];
    return [
      ..._section(tr('Demandes'), [for (final r in requests) _RequestCard(request: r, overview: _all!, onGive: () => _give(r), onRefuse: () => _refuse(r))]),
      ..._section(tr('Équipements à contrôler'), [for (final u in checks) _UnitCard(unit: u, onTap: () => _check(u))]),
      ..._section(tr('Stock bas'), [
        for (final s in low)
          AppCard(
            child: _Line(
              icon: ppeIcon(s.item),
              color: SafeLensColors.amber,
              title: ppeName(s.item, size: s.size),
              subtitle: [if (s.siteName != null) s.siteName!, tr('{0} en stock', [s.quantity])].join(' · '),
              trailing: s.toOrder > 0 ? tr('Commander {0}', [s.toOrder]) : null,
            ),
          ),
      ]),
    ];
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.color, required this.title, required this.subtitle, this.trailing});

  final IconData icon;
  final Color color;
  final String title, subtitle;
  final String? trailing;

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SoftIcon(icon, color: color, background: color.withValues(alpha: 0.12), size: 22),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5, height: 1.25)),
            const SizedBox(height: 3),
            Text(subtitle, style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5, height: 1.35)),
            if (trailing != null) ...[
              const SizedBox(height: 4),
              Text(trailing!, style: TextStyle(color: SafeLensColors.readable(color), fontWeight: FontWeight.w700, fontSize: 13)),
            ],
          ]),
        ),
      ]);
}

class _MineCard extends StatelessWidget {
  const _MineCard({required this.issue, this.busy = false, this.onConfirm, this.onCancel, this.onReplace});

  final PpeIssue issue;
  final bool busy;
  final VoidCallback? onConfirm, onCancel, onReplace;

  @override
  Widget build(BuildContext context) {
    final i = issue;
    final refused = i.status == 'refused';
    final late = i.due && (i.replaceAt?.isBefore(DateTime.now()) ?? false);
    final color = refused || late ? SafeLensColors.red : i.requested || i.due ? SafeLensColors.amber : i.toConfirm ? SafeLensColors.petrol : SafeLensColors.teal;
    final note = refused
        ? '${tr('Refusée')} : ${i.endComment}'
        : i.requested
            ? tr('Demande envoyée, le superviseur va répondre')
            : i.replaceAt != null
                ? tr(late ? 'À remplacer depuis le {0}' : 'À remplacer avant le {0}', [_day(i.replaceAt!)])
                : null;
    return AppCard(
      key: Key('ppe-${i.id}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _Line(
          icon: ppeIcon(i.item),
          color: color,
          title: i.name,
          subtitle: i.givenAt == null
              ? [reasonLabel(i.reason), if (i.siteName != null) i.siteName!].join(' · ')
              : tr('Remis le {0} par {1}', [_day(i.givenAt!), i.givenBy ?? '—']),
          trailing: note,
        ),
        if (onConfirm != null) ...[
          const SizedBox(height: 14),
          GradientButton(key: Key('confirm-${i.id}'), label: tr('Je l’ai reçu'), icon: Icons.check_rounded, busy: busy, onPressed: onConfirm),
        ],
        if (onCancel != null || onReplace != null)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              key: Key(onCancel != null ? 'cancel-${i.id}' : 'replace-${i.id}'),
              onPressed: busy ? null : onCancel ?? onReplace,
              child: Text(onCancel != null ? tr('Annuler la demande') : tr('Remplacer')),
            ),
          ),
      ]),
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({required this.request, required this.overview, required this.onGive, required this.onRefuse});

  final PpeIssue request;
  final PpeOverview overview;
  final VoidCallback onGive, onRefuse;

  @override
  Widget build(BuildContext context) {
    final r = request;
    return AppCard(
      key: Key('request-${r.id}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _Line(
          icon: ppeIcon(r.item),
          color: SafeLensColors.petrol,
          title: r.name,
          subtitle: [r.holderName, if (r.siteName != null) r.siteName!].join(' · '),
          trailing: [reasonLabel(r.reason), if (r.note.isNotEmpty) '« ${r.note} »'].join(' · '),
        ),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: TextButton(key: Key('refuse-${r.id}'), onPressed: onRefuse, child: Text(tr('Refuser')))),
          const SizedBox(width: 10),
          Expanded(flex: 2, child: GradientButton(key: Key('give-${r.id}'), label: tr('Remettre'), onPressed: onGive)),
        ]),
      ]),
    );
  }
}

class _UnitCard extends StatelessWidget {
  const _UnitCard({required this.unit, required this.onTap});

  final PpeUnit unit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final u = unit;
    return AppCard(
      key: Key('unit-${u.id}'),
      onTap: onTap,
      child: _Line(
        icon: ppeIcon(u.item),
        color: u.overdue ? SafeLensColors.red : SafeLensColors.amber,
        title: ppeName(u.item, serial: u.serial),
        subtitle: [if (u.siteName != null) u.siteName!, u.holderName ?? tr('Au magasin')].join(' · '),
        trailing: u.nextCheckAt == null ? null : tr(u.overdue ? 'Contrôle dépassé depuis le {0}' : 'Contrôle avant le {0}', [_day(u.nextCheckAt!)]),
      ),
    );
  }
}
