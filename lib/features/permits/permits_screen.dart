import 'dart:async';

import 'package:flutter/material.dart';
import '../../core/animate.dart';
import '../../core/adaptive.dart';
import '../../core/icons.dart';
import '../../core/live.dart';

import '../../core/i18n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../sites/site.dart';
import '../weather/weather_widgets.dart';
import 'permit.dart';
import 'permit_detail_screen.dart';
import 'permit_form_screen.dart';

/// Permis de travail du site : d'abord ce que j'ai à faire, puis ce qui est arrêté, en cours, en attente.
class PermitsScreen extends StatefulWidget {
  const PermitsScreen({super.key, required this.repository, this.mySites = const {}});

  final PermitsRepository repository;
  final Set<String> mySites;

  @override
  State<PermitsScreen> createState() => _PermitsScreenState();
}

class _PermitsScreenState extends State<PermitsScreen> with LiveScreen {
  @override
  Live get live => widget.repository.api.live;
  @override
  Set<String> get liveTopics => const {'permits'};
  @override
  void onLive() => _load();

  List<Permit>? _items;
  String? _error;
  bool _done = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final done = _done;
    try {
      final items = await widget.repository.list(done: done);
      if (mounted && done == _done) {
        setState(() {
          _items = items;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  void _show(bool done) {
    if (done == _done) return;
    setState(() {
      _done = done;
      _items = null;
    });
    _load();
  }

  Future<void> _open(Permit p, BuildContext from) async {
    await openFrom<void>(from, (_) => PermitDetailScreen(repository: widget.repository, permitId: p.id, preview: p));
    _load();
  }

  Future<void> _ask() async {
    final p = await Navigator.push<Permit>(
      context,
      appRoute((_) => PermitFormScreen(repository: widget.repository, sites: SitesRepository(widget.repository.api), mySites: widget.mySites)),
    );
    if (p == null || !mounted) return;
    await Navigator.push(context, appRoute<void>((_) => PermitDetailScreen(repository: widget.repository, permitId: p.id, preview: p)));
    _load();
  }

  List<(String, List<Permit>)> _groups(List<Permit> all) {
    if (_done) return [('', all)];
    final rest = all.where((p) => p.todo == null);
    Iterable<Permit> of(Set<PermitStatus> s) => rest.where((p) => s.contains(p.status));
    return [
      (tr('À faire par vous'), all.where((p) => p.todo != null).toList()),
      (tr('Travaux arrêtés'), of(const {PermitStatus.suspended, PermitStatus.expired}).toList()),
      (tr('Travaux en cours'), of(const {PermitStatus.active}).toList()),
      (tr('Accordés, pas encore commencés'), of(const {PermitStatus.approved}).toList()),
      (tr('En attente d’une autre personne'), of(const {PermitStatus.requested, PermitStatus.hseReview, PermitStatus.handedBack}).toList()),
    ].where((g) => g.$2.isNotEmpty).toList();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final todo = _done ? 0 : items?.where((p) => p.todo != null).length ?? 0;
    final now = DateTime.now();
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('ask-permit'),
        onPressed: _ask,
        icon: const AppIcon(Icons.add_rounded),
        label: Text(tr('Demander un permis')),
      ),
      body: RefreshIndicator.adaptive(
        onRefresh: _load,
        color: SafeLensColors.orange,
        edgeOffset: 160,
        child: CustomScrollView(slivers: [
          PhotoAppBar(
            title: tr('Permis de travail'),
            subtitle: items == null ? tr('Chargement…') : todo > 0 ? tr('{0} à faire par vous', [todo]) : tr('Rien à faire pour vous'),
            photo: Photos.platform,
            dust: Dust.none,
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            sliver: SliverToBoxAdapter(
              child: AppSegmented<bool>(
                segments: {false: tr('En cours'), true: tr('Terminés')},
                value: _done,
                onChanged: _show,
              ),
            ),
          ),
          if (items == null && _error != null)
            SliverToBoxAdapter(child: EmptyState(icon: Icons.wifi_off_rounded, text: _error!, photo: Photos.platform, action: tr('Réessayer'), onAction: _load))
          else if (items == null)
            const SliverToBoxAdapter(child: SkeletonList(height: 120))
          else if (items.isEmpty)
            SliverToBoxAdapter(
              child: EmptyState(icon: Icons.assignment_outlined, text: _done ? tr('Aucun permis terminé.') : tr('Aucun permis en cours.\nUn travail dangereux ? Demandez-en un avant de commencer.')),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
              sliver: SliverList.list(children: [
                for (final (title, list) in _groups(items)) ...[
                  if (title.isEmpty)
                    const SizedBox(height: 14)
                  else
                    Padding(padding: const EdgeInsets.fromLTRB(4, 20, 4, 10), child: SectionTitle(title, action: '${list.length}')),
                  for (final (n, p) in list.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: PermitCard(permit: p, now: now, onTap: (from) => _open(p, from))
                          .animate(delay: (50 * n.clamp(0, 6)).ms)
                          .fadeIn(duration: 300.ms)
                          .slideY(begin: 0.12, curve: Curves.easeOutCubic),
                    ),
                ],
              ]),
            ),
        ]),
      ),
    );
  }
}

class PermitCard extends StatelessWidget {
  const PermitCard({super.key, required this.permit, required this.now, required this.onTap});

  final Permit permit;
  final DateTime now;
  final void Function(BuildContext from) onTap;

  @override
  Widget build(BuildContext context) {
    final p = permit;
    final todo = p.todo;
    return AppCard(
      key: Key('permit-${p.id}'),
      onTap: () => onTap(context),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SoftIcon(permitIcon(p.type), color: p.status.color, background: p.status.color.withValues(alpha: 0.12), size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5, height: 1.25)),
              const SizedBox(height: 3),
              Text([permitTypeLabel(p.type), if (p.siteName != null) p.siteName!, whereText(p.zoneName, p.place)].join(' · '),
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5, height: 1.35)),
            ]),
          ),
        ]),
        if (p.running) ...[
          const SizedBox(height: 12),
          PermitTimeBar(permit: p, now: now),
          const SizedBox(height: 6),
          Wrap(alignment: WrapAlignment.spaceBetween, spacing: 8, children: [
            Text(spanText(p.startAt, p.endAt), style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5)),
            Text(p.timeLeft(now),
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: p.overdue ? SafeLensColors.readable(SafeLensColors.red) : SafeLensColors.ink)),
          ]),
        ],
        if (p.weather.isNotEmpty) ...[
          const SizedBox(height: 10),
          Align(alignment: AlignmentDirectional.centerStart, child: PermitWeatherChip(p.weather)),
        ],
        const SizedBox(height: 10),
        Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 6, children: [
          PermitChip(p.status),
          if (todo != null)
            Text(todo, style: TextStyle(color: SafeLensColors.readable(SafeLensColors.orange), fontWeight: FontWeight.w700))
          else if (!p.running)
            Text(dayText(p.startAt), style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5)),
        ]),
      ]),
    );
  }
}
