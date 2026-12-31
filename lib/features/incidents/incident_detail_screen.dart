import 'package:flutter/material.dart';
import '../../core/animate.dart';
import '../../core/adaptive.dart';
import '../../core/glass.dart';
import '../../core/icons.dart';
import '../../core/live.dart';
import '../../core/i18n.dart';

import '../../core/api_client.dart';
import '../../core/sheets.dart';
import '../../core/theme.dart';
import '../../core/photo_view.dart';
import '../../core/ui.dart';
import '../actions/actions_screen.dart';
import '../actions/corrective_action.dart';
import '../permits/permit.dart' show number;
import '../sites/site.dart';
import '../sites/zone_chips.dart';
import '../weather/weather.dart';
import '../weather/weather_widgets.dart';
import 'incident.dart';
import 'incidents_repository.dart';
import 'review.dart';
import 'widgets/badges.dart';

class IncidentDetailScreen extends StatefulWidget {
  const IncidentDetailScreen({
    super.key,
    required this.repository,
    required this.incidentId,
    this.preview,
    this.headers = const {},
  });

  final IncidentsRepository repository;
  final String incidentId;

  /// Incident déjà connu (liste) : affiché tout de suite, pour une transition fluide.
  final Incident? preview;

  /// En-têtes d'authentification déjà lus (pour afficher la photo sans attendre).
  final Map<String, String> headers;

  @override
  State<IncidentDetailScreen> createState() => _IncidentDetailScreenState();
}

class _IncidentDetailScreenState extends State<IncidentDetailScreen> with LiveScreen {
  @override
  Live get live => widget.repository.api.live;
  @override
  Set<String> get liveTopics => const {'incidents'};
  @override
  void onLive() => _load();

  late Incident? _incident = widget.preview;
  String? _error;
  bool _busy = false;
  late Map<String, String> _headers = widget.headers;
  late final _actionsApi = ActionsRepository(widget.repository.api);
  List<CorrectiveAction>? _actions;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final h = await widget.repository.api.authHeaders();
      final i = await widget.repository.get(widget.incidentId);
      if (mounted) {
        setState(() {
          _headers = h;
          _incident = i;
          _error = null;
        });
      }
      await _loadActions();
      if (i.canSetZone && _zones.isEmpty) await _loadZones(i.siteId);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  /// Zones du site, pour un responsable : sans elles, on ne sait pas quelle partie du site a le plus d'incidents.
  List<SiteZone> _zones = const [];

  Future<void> _loadZones(String? siteId) async {
    try {
      final s = (await SitesRepository(widget.repository.api).list()).where((s) => s.id == siteId).firstOrNull;
      if (mounted && s != null) setState(() => _zones = s.zones);
    } catch (_) {}
  }

  Future<void> _setZone() async {
    final i = _incident!;
    final id = await showAppSheet<String>(
      context,
      (ctx) => SheetBody(title: tr('Dans quelle zone ?'), hint: i.siteName, children: [
        ZoneChips(zones: _zones, value: i.zoneId, title: false, onChanged: (z) => Navigator.pop(ctx, z ?? '')),
      ]),
    );
    if (id == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final next = await widget.repository.setZone(i.id, id.isEmpty ? null : id);
      if (mounted) setState(() => _incident = next);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorText(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Étapes où des actions correctives existent.
  static const _withActions = {IncidentStatus.approved, IncidentStatus.actionsInProgress, IncidentStatus.verification, IncidentStatus.closed};

  Future<void> _loadActions() async {
    if (!_withActions.contains(_incident?.status)) return;
    try {
      final l = await _actionsApi.forIncident(widget.incidentId);
      if (mounted) setState(() => _actions = l);
    } catch (_) {} // hors ligne : le rapport reste lisible sans elles
  }

  /// Valider, renvoyer, lancer les actions, vérifier, clôturer.
  Future<void> _decide(IncidentStatus to) async {
    final i = _incident!;
    if (i.status == IncidentStatus.approved && to == IncidentStatus.actionsInProgress) return _assign();
    Incident? next;
    if (DecisionBar.isStepBack(i, to) || to == IncidentStatus.closed) {
      next = await askText<Incident>(context,
          title: DecisionBar.label(i, to),
          hint: '${i.reference} · ${i.title}',
          label: to == IncidentStatus.closed ? tr('Remarque') : to == IncidentStatus.returned ? tr('Ce que le déclarant doit corriger') : tr('Ce qui reste à faire'),
          required: DecisionBar.isStepBack(i, to),
          quick: to == IncidentStatus.returned ? const ['Ajouter une photo', 'Préciser le lieu', 'Description trop courte'] : const [],
          action: DecisionBar.label(i, to),
          onSend: (t) => widget.repository.transition(i.id, to, comment: t.isEmpty ? null : t));
    } else {
      setState(() => _busy = true);
      try {
        next = await widget.repository.transition(i.id, to);
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorText(e))));
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
    if (next == null || !mounted) return;
    setState(() => _incident = next);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(switch (to) {
      IncidentStatus.approved => tr('Rapport validé. Assignez maintenant une action.'),
      IncidentStatus.returned => tr('Rapport renvoyé au déclarant'),
      IncidentStatus.closed => tr('Incident clôturé'),
      _ => next.status.label,
    })));
    await _loadActions();
  }

  Future<void> _assign() async {
    final i = _incident!;
    final done = {for (final a in _actions ?? const <CorrectiveAction>[]) a.title};
    final ok = await askAction(context, incident: i, repository: _actionsApi, ideas: i.aiDraft.actions.where((a) => !done.contains(a)).toList());
    if (!ok || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Action assignée'))));
    await _load(); // le rapport passe en « actions en cours »
  }

  Future<void> _openAction(CorrectiveAction a) async {
    final changed = await Navigator.push(context, appRoute<bool>((_) => ActionDetailScreen(repository: _actionsApi, action: a)));
    if (changed == true && mounted) await _load();
  }

  Future<void> _resubmit() async {
    setState(() => _busy = true);
    try {
      final i = await widget.repository.transition(widget.incidentId, IncidentStatus.submitted);
      if (!mounted) return;
      setState(() => _incident = i);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Rapport renvoyé au superviseur'))));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editDescription() async {
    final i = _incident!;
    final ctrl = TextEditingController(text: i.description);
    final text = await openSheet<String>(
      context,
      Builder(
        builder: (ctx) => SheetBody(title: tr('Corriger la description'), children: [
          TextField(controller: ctrl, minLines: 4, maxLines: 8, autofocus: true),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: Text(tr('Enregistrer'))),
        ]),
      ),
    );
    if (text == null || text.trim() == i.description) return;
    try {
      final updated = await widget.repository.update(i.id, {'description': text.trim()});
      if (mounted) setState(() => _incident = updated);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final i = _incident;
    if (i == null) {
      return Scaffold(
        appBar: const TopBar(),
        body: Center(
          child: _error == null
              ? const Spinner(size: 32)
              : Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)),
        ),
      );
    }
    final photo = i.photos.isEmpty ? null : widget.repository.api.absolute(i.photos.first.url);
    final canSend = i.allowedTransitions.contains(IncidentStatus.submitted);
    final decisions = DecisionBar.of(i);
    // Rien à décider tant qu'une action n'est pas réalisée : le serveur refuserait la vérification.
    final waiting = i.status == IncidentStatus.actionsInProgress && (_actions?.any((a) => a.status == ActionStatus.open) ?? true);
    return Scaffold(
      body: RefreshIndicator.adaptive(
        onRefresh: _load,
        color: SafeLensColors.orange,
        child: CustomScrollView(slivers: [
          SliverAppBar(
            expandedHeight: 300,
            pinned: true,
            stretch: true,
            backgroundColor: SafeLensColors.night,
            foregroundColor: Colors.white,
            leadingWidth: isIos ? 68 : null,
            leading: isIos
                ? Center(child: GlassButton(icon: Icons.arrow_back_rounded, label: MaterialLocalizations.of(context).backButtonTooltip, onTap: () => Navigator.pop(context)))
                : Padding(
                    padding: const EdgeInsets.all(8),
                    child: _RoundButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.pop(context)),
                  ),
            title: Text(i.reference, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            flexibleSpace: FlexibleSpaceBar(
              stretchModes: const [StretchMode.zoomBackground],
              background: Stack(fit: StackFit.expand, children: [
                Hero(
                  tag: 'incident-photo-${i.id}',
                  child: photo == null
                      ? DecoratedBox(
                          decoration: const BoxDecoration(gradient: SafeLensGradients.hero),
                          child: AppIcon(i.type.icon, size: 90, color: Colors.white.withValues(alpha: 0.5)),
                        )
                      : Image.network(photo, headers: _headers, fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const DecoratedBox(decoration: BoxDecoration(gradient: SafeLensGradients.hero))),
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x66000000), Colors.transparent, Color(0xE6082E39)],
                      stops: [0, 0.4, 1],
                    ),
                  ),
                ),
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: 20,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Wrap(spacing: 6, children: [StatusChip(i.status), SeverityChip(i.severity)]),
                    const SizedBox(height: 10),
                    Text(i.title,
                        style: const TextStyle(color: Colors.white, fontSize: 24, height: 1.2, fontWeight: FontWeight.w700)),
                  ]).animate().fadeIn(delay: 200.ms).slideY(begin: 0.2),
                ),
                if (photo != null)
                  Positioned.fill(
                    child: Semantics(
                      button: true,
                      label: tr('Agrandir la photo'),
                      child: GestureDetector(key: const Key('open-photo'), behavior: HitTestBehavior.opaque, onTap: () => openPhoto(context, photo, _headers)),
                    ),
                  ),
              ]),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 120),
            sliver: SliverList.list(children: [
              if (i.status == IncidentStatus.returned)
                Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: SafeLensColors.softAmber, borderRadius: BorderRadius.circular(20)),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const AppIcon(Icons.assignment_return_outlined, color: SafeLensColors.amber),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(tr('À corriger'), style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF9A6200))),
                        const SizedBox(height: 4),
                        Text(i.returnComment ?? tr('Le superviseur a renvoyé ce rapport.')),
                      ]),
                    ),
                  ]),
                ),
              Row(children: [
                _Fact(icon: Icons.calendar_today_rounded, label: tr('Date'), value: formatDateTime(i.occurredAt), color: SafeLensColors.petrol),
                const SizedBox(width: 10),
                _Fact(icon: i.type.icon, label: tr('Type'), value: i.type.label, color: SafeLensColors.orange),
              ]),
              const SizedBox(height: 10),
              if (i.siteName != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: AppCard(
                    child: Row(children: [
                      SoftIcon(Icons.oil_barrel_rounded, color: SafeLensColors.orange, background: SafeLensColors.softOrange),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(tr('Site'), style: TextStyle(color: SafeLensColors.muted, fontSize: 11.5)),
                          Text(i.siteName!, style: const TextStyle(fontWeight: FontWeight.w700)),
                          if (i.zoneName != null) Text(i.zoneName!, key: const Key('incident-zone'), style: TextStyle(color: SafeLensColors.muted, height: 1.4)),
                        ]),
                      ),
                      if (_zones.isNotEmpty) TextButton(key: const Key('set-zone'), onPressed: _busy ? null : _setZone, child: Text(i.zoneName == null ? tr('Préciser la zone') : tr('Changer'))),
                    ]),
                  ),
                ),
              if (i.place.isNotEmpty || i.lat != null)
                AppCard(
                  child: Row(children: [
                    SoftIcon(Icons.place_rounded, color: SafeLensColors.teal, background: SafeLensColors.softTeal),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(i.place.isEmpty ? tr('Position GPS') : i.place, style: const TextStyle(fontWeight: FontWeight.w700)),
                        if (i.lat != null)
                          Text('${i.lat!.toStringAsFixed(5)}, ${i.lng!.toStringAsFixed(5)}',
                              style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5)),
                      ]),
                    ),
                  ]),
                ),
              if (i.weather case final w?)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: AppCard(
                    key: const Key('incident-weather'),
                    child: Row(children: [
                      SoftIcon(w.level > 0 ? w.worst.icon : Icons.wb_sunny_rounded, color: levelTone(w.level).text, background: levelTone(w.level).back),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(tr('Météo à ce moment'), style: TextStyle(color: SafeLensColors.muted, fontSize: 11.5)),
                          Text('${number(w.temp)} °C · ${tr('rafales {0} km/h', [w.gust.round()])}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        ]),
                      ),
                      if (w.level > 0) LevelChip(w.level, text: w.worst.label),
                    ]),
                  ),
                ),
              if (i.photos.length > 1) ...[
                const SizedBox(height: 14),
                SizedBox(
                  height: 110,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: i.photos.length - 1,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (_, n) => GestureDetector(
                      onTap: () => openPhoto(context, widget.repository.api.absolute(i.photos[n + 1].url), _headers),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: Image.network(widget.repository.api.absolute(i.photos[n + 1].url),
                            headers: _headers, width: 140, height: 110, fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(width: 140, color: SafeLensColors.line)),
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              _Card(
                title: tr('Description'),
                icon: Icons.notes_rounded,
                trailing: i.canEdit ? IconButton(tooltip: tr('Corriger'), onPressed: _editDescription, icon: const AppIcon(Icons.edit_outlined)) : null,
                child: Text(i.description.isEmpty ? tr('Aucune description.') : i.description, style: const TextStyle(height: 1.45)),
              ),
              if (_actions != null && _withActions.contains(i.status))
                ActionsCard(actions: _actions!, onOpen: _openAction, onAdd: const {IncidentStatus.actionsInProgress, IncidentStatus.verification}.contains(i.status) && decisions.isNotEmpty ? _assign : null),
              for (final a in i.audios)
                _Card(
                  title: tr('Note vocale'),
                  icon: Icons.graphic_eq_rounded,
                  child: Text(
                    switch (a.transcriptStatus) {
                      'done' => a.transcriptText.isEmpty ? tr('(rien de compréhensible)') : '« ${a.transcriptText} »',
                      'pending' => tr('Transcription en cours… tirez pour actualiser.'),
                      'failed' => tr('Transcription impossible.'),
                      _ => tr('Transcription non disponible.'),
                    },
                    style: const TextStyle(fontStyle: FontStyle.italic, height: 1.45),
                  ),
                ),
              _Card(
                title: tr('Suivi'),
                icon: Icons.timeline_rounded,
                child: Column(children: [
                  for (final (n, h) in i.history.reversed.indexed) _TimelineRow(entry: h, first: n == 0, last: n == i.history.length - 1),
                ]),
              ),
              if (_error != null) Text(_error!, style: const TextStyle(color: SafeLensColors.red)),
            ].animate(interval: 60.ms).fadeIn(duration: 350.ms).slideY(begin: 0.08)),
          ),
        ]),
      ),
      bottomNavigationBar: canSend
          ? BottomActions(child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: GradientButton(
                  label: i.status == IncidentStatus.returned ? tr('Renvoyer au superviseur') : tr('Envoyer'),
                  icon: Icons.send_rounded,
                  busy: _busy,
                  onPressed: _resubmit,
                ),
              ),
            ))
          : decisions.isNotEmpty && !waiting
              ? BottomActions(child: DecisionBar(incident: i, busy: _busy, onDecide: _decide))
              : null,
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.25), shape: BoxShape.circle),
          child: AppIcon(icon, color: Colors.white),
        ),
      );
}

class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.label, required this.value, required this.color});

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Expanded(
        child: AppCard(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            SoftIcon(icon, color: color, background: color.withValues(alpha: 0.12), size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: TextStyle(color: SafeLensColors.muted, fontSize: 11.5)),
                FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text(value, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
              ]),
            ),
          ]),
        ),
      );
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.entry, required this.first, required this.last});

  final HistoryEntry entry;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final c = entry.to.color;
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 22,
          child: Column(children: [
            Container(
              margin: const EdgeInsets.only(top: 3),
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: first ? c : SafeLensColors.card,
                shape: BoxShape.circle,
                border: Border.all(color: c, width: 3),
                boxShadow: first ? [BoxShadow(color: c.withValues(alpha: 0.4), blurRadius: 8)] : null,
              ),
            ),
            if (!last) Expanded(child: Container(width: 2, color: SafeLensColors.line)),
          ]),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(entry.to.label, style: TextStyle(fontWeight: FontWeight.w700, color: SafeLensColors.readable(c))),
              Text('${entry.by} · ${formatDateTime(entry.at)}', style: TextStyle(fontSize: 12.5, color: SafeLensColors.muted)),
              if (entry.comment != null && entry.comment!.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(entry.comment!),
              ],
            ]),
          ),
        ),
      ]),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.child, this.trailing, this.icon});

  final String title;
  final Widget child;
  final Widget? trailing;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: AppCard(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (icon != null) ...[AppIcon(icon, size: 18, color: SafeLensColors.petrol), const SizedBox(width: 8)],
              Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
              if (trailing != null) trailing!,
            ]),
            const SizedBox(height: 8),
            Padding(padding: const EdgeInsets.only(right: 8), child: child),
          ]),
        ),
      );
}
