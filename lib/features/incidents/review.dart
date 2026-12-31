import 'package:flutter/material.dart';

import '../../core/adaptive.dart';
import '../../core/forms.dart';
import '../../core/i18n.dart';
import '../../core/live.dart';
import '../../core/icons.dart';
import '../../core/motion.dart';
import '../../core/sheets.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../actions/actions_screen.dart';
import '../actions/corrective_action.dart';
import '../auth/user.dart';
import 'incident.dart';
import 'incident_detail_screen.dart';
import 'incidents_repository.dart';
import 'widgets/badges.dart';

/// Superviseur et responsable HSE : ils décident de la suite d'un rapport, depuis le terrain.
bool reviews(User? u) => u?.role == Role.supervisor || u?.role == Role.hseManager;

/// Rapports qui attendent une décision de cette personne, les plus graves d'abord.
class ReviewScreen extends StatefulWidget {
  const ReviewScreen({super.key, required this.repository, required this.user});

  final IncidentsRepository repository;
  final User user;

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> with LiveScreen {
  @override
  Live get live => widget.repository.api.live;
  @override
  Set<String> get liveTopics => const {'incidents'};
  @override
  void onLive() => _load();

  List<Incident>? _items;
  Map<String, String> _headers = const {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final h = await widget.repository.api.authHeaders();
      final r = await widget.repository.toReview(widget.user);
      if (!mounted) return;
      setState(() {
        _headers = h;
        _items = [...r.items]..sort((a, b) => b.severity.index != a.severity.index ? b.severity.index - a.severity.index : a.occurredAt.compareTo(b.occurredAt));
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _open(Incident i) async {
    await Navigator.push(context, appRoute<void>((_) => IncidentDetailScreen(repository: widget.repository, incidentId: i.id, preview: i, headers: _headers)));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      body: RefreshIndicator.adaptive(
        onRefresh: _load,
        color: SafeLensColors.orange,
        edgeOffset: 160,
        child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
          PhotoAppBar(
            title: tr('Rapports à traiter'),
            subtitle: items == null ? tr('Chargement…') : items.isEmpty ? tr('Rien à faire pour l’instant') : tr('Les plus graves d’abord'),
            photo: Photos.platform,
          ),
          if (_error != null)
            SliverToBoxAdapter(child: EmptyState(icon: Icons.wifi_off_rounded, text: _error!, photo: Photos.platform, action: tr('Réessayer'), onAction: _load))
          else if (items == null)
            const SliverToBoxAdapter(child: SkeletonList())
          else if (items.isEmpty)
            SliverToBoxAdapter(child: EmptyState(icon: Icons.task_alt_rounded, text: tr('Aucun rapport n’attend votre décision.'), photo: Photos.platform))
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              sliver: SliverList.separated(
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (_, n) => _ReviewCard(incident: items[n], url: items[n].photos.isEmpty ? null : widget.repository.api.absolute(items[n].photos.first.url), headers: _headers, onTap: () => _open(items[n])),
              ),
            ),
        ]),
      ),
    );
  }
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({required this.incident, required this.url, required this.headers, required this.onTap});

  final Incident incident;
  final String? url;
  final Map<String, String> headers;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final i = incident;
    final Widget blank = ColoredBox(color: i.severity.color.withValues(alpha: 0.12), child: Center(child: AppIcon(i.type.icon, color: i.severity.color, size: 26)));
    return AppCard(
      key: Key('review-${i.id}'),
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(width: 72, height: 72, child: url == null ? blank : Image.network(url!, headers: headers, fit: BoxFit.cover, cacheWidth: 216, errorBuilder: (_, __, ___) => blank)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(i.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, height: 1.3)),
            const SizedBox(height: 3),
            Text([i.siteName ?? i.place, i.reporterName].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [SeverityChip(i.severity), StatusChip(i.status)]),
          ]),
        ),
      ]),
    );
  }
}

/// Boutons du bas d'un rapport : la suite logique en grand, le retour en arrière à côté.
class DecisionBar extends StatelessWidget {
  const DecisionBar({super.key, required this.incident, required this.busy, required this.onDecide});

  final Incident incident;
  final bool busy;
  final void Function(IncidentStatus to) onDecide;

  /// Envoyer appartient au déclarant : ce bouton-là est à part.
  static List<IncidentStatus> of(Incident i) => i.allowedTransitions.where((t) => t != IncidentStatus.submitted).toList();

  static bool isStepBack(Incident i, IncidentStatus to) => i.commentFor.contains(to);

  static String label(Incident i, IncidentStatus to) => switch (to) {
        IncidentStatus.approved => tr('Valider le rapport'),
        IncidentStatus.returned => tr('Renvoyer'),
        // Un rapport validé avance avec sa première action : c'est elle que l'on demande.
        IncidentStatus.actionsInProgress => i.status == IncidentStatus.verification ? tr('Rouvrir') : tr('Assigner une action'),
        IncidentStatus.verification => tr('Passer en vérification'),
        IncidentStatus.closed => tr('Clôturer'),
        _ => to.label,
      };

  @override
  Widget build(BuildContext context) {
    final all = of(incident);
    final back = all.where((t) => isStepBack(incident, t)).firstOrNull;
    final next = all.where((t) => !isStepBack(incident, t)).firstOrNull;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(children: [
          if (back != null)
            Expanded(
              flex: 2,
              child: OutlinedButton(
                key: Key('decide-${back.name}'),
                onPressed: busy ? null : () => onDecide(back),
                style: OutlinedButton.styleFrom(
                    minimumSize: Size.fromHeight(isIos ? 52 : 56), padding: const EdgeInsets.symmetric(horizontal: 8), foregroundColor: SafeLensColors.ink, side: isIos ? BorderSide.none : BorderSide(color: SafeLensColors.line, width: 1.5)),
                child: Text(label(incident, back), textAlign: TextAlign.center),
              ),
            ),
          if (back != null && next != null) const SizedBox(width: 10),
          if (next != null)
            Expanded(
              flex: 3,
              child: GradientButton(key: Key('decide-${next.name}'), label: label(incident, next), icon: Icons.check_rounded, busy: busy, onPressed: () => onDecide(next)),
            ),
        ]),
      ),
    );
  }
}

/// Actions correctives d'un rapport : qui fait quoi, pour quand.
class ActionsCard extends StatelessWidget {
  const ActionsCard({super.key, required this.actions, required this.onOpen, this.onAdd});

  final List<CorrectiveAction> actions;
  final void Function(CorrectiveAction a) onOpen;

  /// Null si la personne ne peut pas en assigner.
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: AppCard(
          key: const Key('actions-card'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              AppIcon(Icons.task_alt_rounded, size: 18, color: SafeLensColors.petrol),
              const SizedBox(width: 8),
              Expanded(child: Text(tr('Actions correctives'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
            ]),
            if (actions.isEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(tr('Aucune action assignée.'), style: TextStyle(color: SafeLensColors.muted))),
            for (final a in actions)
              InkWell(
                key: Key('incident-action-${a.id}'),
                onTap: () => onOpen(a),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(children: [
                    Container(width: 4, height: 40, decoration: BoxDecoration(color: a.color, borderRadius: BorderRadius.circular(4))),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(a.title, style: const TextStyle(fontWeight: FontWeight.w600, height: 1.3)),
                        Text([if (a.assignee != null) a.assignee!, formatDay(a.dueDate), a.statusLabel].join(' · '), style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5)),
                      ]),
                    ),
                    AppIcon(Icons.chevron_right_rounded, color: SafeLensColors.muted, size: 20),
                  ]),
                ),
              ),
            if (onAdd != null) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: const Key('add-action'),
                onPressed: onAdd,
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), foregroundColor: SafeLensColors.ink, side: isIos ? BorderSide.none : BorderSide(color: SafeLensColors.line, width: 1.5)),
                icon: const AppIcon(Icons.add_rounded, size: 20),
                label: Text(tr('Assigner une action')),
              ),
            ],
          ]),
        ),
      );
}

/// Assigner une action : quoi, à qui, pour quand.
Future<bool> askAction(BuildContext context, {required Incident incident, required ActionsRepository repository, List<String> ideas = const []}) async =>
    await openSheet<bool>(context, _ActionSheet(incident: incident, repository: repository, ideas: ideas)) ?? false;

class _ActionSheet extends StatefulWidget {
  const _ActionSheet({required this.incident, required this.repository, required this.ideas});
  final Incident incident;
  final ActionsRepository repository;
  final List<String> ideas;

  @override
  State<_ActionSheet> createState() => _ActionSheetState();
}

class _ActionSheetState extends State<_ActionSheet> with FormRunner {
  final _title = TextEditingController();
  List<Assignee> _people = const [];
  String? _who;
  late DateTime _due = _inDays(7);
  int? _days = 7;

  static DateTime _inDays(int n) {
    final d = DateTime.now().add(Duration(days: n));
    return DateTime(d.year, d.month, d.day, 12); // midi : le même jour quel que soit le fuseau
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final all = await widget.repository.people();
      final site = widget.incident.siteId;
      // D'abord ceux du site, puis les autres.
      all.sort((a, b) => a.worksOn(site) != b.worksOn(site) ? (a.worksOn(site) ? -1 : 1) : a.name.compareTo(b.name));
      if (!mounted) return;
      setState(() {
        _people = all;
        _who ??= all.where((p) => p.id == widget.incident.reporterId).firstOrNull?.id;
      });
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _other() async {
    final d = await pickDateTime(context, initial: _due, first: DateTime.now(), last: DateTime.now().add(const Duration(days: 365)));
    if (d == null || !mounted) return;
    setState(() {
      _due = DateTime(d.year, d.month, d.day, 12);
      _days = null;
    });
  }

  Future<void> _send() async {
    final title = _title.text.trim();
    final ok = await run(() => widget.repository.assign(widget.incident.id, title: title, assigneeId: _who!, dueDate: _due, suggested: widget.ideas.contains(title)));
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final site = widget.incident.siteId;
    final ready = _title.text.trim().length >= 3 && _who != null;
    return SheetBody(title: tr('Assigner une action'), hint: '${widget.incident.reference} · ${widget.incident.title}', children: [
      if (widget.ideas.isNotEmpty) ...[
        for (final (n, idea) in widget.ideas.take(3).indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Pressable(
              key: Key('idea-$n'),
              onTap: () => setState(() => _title.text = idea),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  color: SafeLensColors.softPetrol,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _title.text == idea ? SafeLensColors.petrol : Colors.transparent, width: 1.5),
                ),
                child: Text(idea, style: TextStyle(height: 1.35, color: SafeLensColors.readable(SafeLensColors.petrol, on: SafeLensColors.softPetrol))),
              ),
            ),
          ),
        const SizedBox(height: 6),
      ],
      TextField(
        key: const Key('action-title'),
        controller: _title,
        minLines: 1,
        maxLines: 3,
        maxLength: 200,
        textCapitalization: TextCapitalization.sentences,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(labelText: tr('Ce qu’il faut faire'), counterText: ''),
      ),
      const SizedBox(height: 14),
      AppSelect<String>(
        key: const Key('action-who'),
        label: tr('Qui s’en occupe ?'),
        hint: _people.isEmpty ? tr('Chargement…') : tr('Choisir une personne'),
        value: _who,
        options: [for (final p in _people) (value: p.id, label: p.worksOn(site) ? p.name : tr('{0} (autre site)', [p.name]), icon: null)],
        onChanged: (v) => setState(() => _who = v),
      ),
      const SizedBox(height: 16),
      Text(tr('Pour quand ?'), style: const TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 4, children: [
        for (final (n, label) in [(0, tr('Aujourd’hui')), (1, tr('Demain')), (3, tr('3 jours')), (7, tr('1 semaine'))])
          ChoiceChip(
            key: Key('due-$n'),
            label: Text(label),
            selected: _days == n,
            showCheckmark: false,
            onSelected: (_) => setState(() {
              _days = n;
              _due = _inDays(n);
            }),
          ),
        ChoiceChip(key: const Key('due-other'), label: Text(_days == null ? formatDay(_due) : tr('Autre date')), selected: _days == null, showCheckmark: false, onSelected: (_) => _other()),
      ]),
      FormError(error),
      const SizedBox(height: 18),
      GradientButton(key: const Key('action-send'), label: tr('Assigner'), icon: Icons.check_rounded, busy: busy, onPressed: ready ? _send : null),
    ]);
  }
}
