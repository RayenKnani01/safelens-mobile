import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/adaptive.dart';
import '../../core/forms.dart';
import '../../core/i18n.dart';
import '../../core/live.dart';
import '../../core/icons.dart';
import '../../core/sheets.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../permits/permit.dart';
import 'weather.dart';

/// Pastille d'un niveau.
class LevelChip extends StatelessWidget {
  const LevelChip(this.level, {super.key, this.text, this.icon});
  final int level;
  final String? text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final tone = levelTone(level);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: tone.back, borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[AppIcon(icon, size: 14, color: tone.text), const SizedBox(width: 5)],
        Flexible(child: Text(text ?? levelLabel(level), style: TextStyle(color: tone.text, fontWeight: FontWeight.w700, fontSize: 12.5))),
      ]),
    );
  }
}

/// Rappel court sur la carte d'un permis.
class PermitWeatherChip extends StatelessWidget {
  const PermitWeatherChip(this.risks, {super.key});
  final List<Episode> risks;

  @override
  Widget build(BuildContext context) {
    final r = risks.firstWhere((x) => x.stop, orElse: () => risks.first);
    return LevelChip(r.stop ? 3 : 1, icon: r.hazard.icon, text: '${r.title} ${span(r.from, r.to)}');
  }
}

/// Carte d'accueil : le site le plus exposé de la personne. Rien tant que la météo est inconnue.
class WeatherCard extends StatefulWidget {
  const WeatherCard({super.key, required this.repository, required this.mySites, required this.onOpen, this.margin = EdgeInsets.zero});

  final WeatherRepository repository;
  final Set<String> mySites;
  final void Function(String siteId) onOpen;
  final EdgeInsets margin;

  @override
  State<WeatherCard> createState() => WeatherCardState();
}

class WeatherCardState extends State<WeatherCard> with LiveScreen {
  @override
  Live get live => widget.repository.api.live;
  @override
  Set<String> get liveTopics => const {'weather'};
  @override
  void onLive() => reload();

  WeatherInfo<List<SiteWeather>>? _info;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    reload();
    _timer = Timer.periodic(const Duration(minutes: 10), (_) => reload());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> reload() async {
    try {
      final i = await widget.repository.sites();
      if (mounted) setState(() => _info = i);
    } catch (_) {} // sans météo, l'accueil reste comme avant
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final s = info == null || info.old ? null : siteToWatch(info.data, widget.mySites);
    if (s == null || s.days.isEmpty) return const SizedBox.shrink();
    final level = s.today;
    final e = level > 0 ? s.days.first.episodes.firstOrNull : null;
    final others = info!.data.where((x) => x.siteId != s.siteId && (widget.mySites.isEmpty ? !x.office : widget.mySites.contains(x.siteId)) && x.today >= 2).length;
    final danger = level == 3;
    final fg = danger ? Colors.white : SafeLensColors.ink;
    final soft = danger ? const Color(0xF2FFFFFF) : SafeLensColors.muted;
    return Padding(
      padding: widget.margin,
      child: Semantics(
        button: true,
        child: Pressable(
          onTap: () => widget.onOpen(s.siteId),
          scale: 0.98,
          child: Container(
            key: const Key('weather-card'),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: danger ? const Color(0xFFD92D45) : SafeLensColors.card,
              borderRadius: BorderRadius.circular(SafeLensRadius.card),
              boxShadow: SafeLensShadows.card,
            ),
            child: Row(children: [
              Container(
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: danger ? const Color(0x33FFFFFF) : levelTone(level).back, borderRadius: BorderRadius.circular(14)),
                child: AppIcon(e?.hazard.icon ?? Icons.wb_sunny_rounded, size: 25, color: danger ? Colors.white : levelTone(level).text),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e == null ? tr('Météo : rien à signaler') : '${e.title} ${span(e.from, e.to)}', style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 15.5, height: 1.3)),
                  const SizedBox(height: 2),
                  Text(
                    [if (info.replay != null) tr('ESSAI'), s.name, if (others > 0) tr('et {0} autre(s) site(s)', [others])].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: soft, fontSize: 13),
                  ),
                ]),
              ),
              const SizedBox(width: 10),
              Text('${(s.now?.temp ?? s.days.first.tempMax).round()}°', style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 24)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Avis météo sur un travail : ce qui est prévu, et quoi changer.
class WorkWeather extends StatelessWidget {
  const WorkWeather(this.risks, {super.key, this.action});
  final List<Episode> risks;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final stop = risks.any((r) => r.stop);
    final c = stop ? SafeLensColors.red : SafeLensColors.amber;
    final back = stop ? SafeLensColors.softRed : SafeLensColors.softAmber;
    return Container(
      key: const Key('work-weather'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: back, borderRadius: BorderRadius.circular(SafeLensRadius.card)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(
          stop ? tr('Météo dangereuse prévue : ce travail ne doit pas se faire à ces horaires') : tr('Météo difficile à ces horaires'),
          style: TextStyle(fontWeight: FontWeight.w700, height: 1.35, color: SafeLensColors.readable(c, on: back)),
        ),
        for (final r in risks) ...[
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AppIcon(r.hazard.icon, size: 20, color: SafeLensColors.readable(c, on: back)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${r.title}, ${dayName(r.from).toLowerCase()} ${span(r.from, r.to)}', style: const TextStyle(fontWeight: FontWeight.w600, height: 1.35)),
                Text('${r.peakText}. ${r.forWork}', style: const TextStyle(fontSize: 13.5, height: 1.4)),
              ]),
            ),
          ]),
        ],
        if (action != null) ...[const SizedBox(height: 12), action!],
      ]),
    );
  }
}

/// Vérifie la météo d'un créneau pendant la saisie, et propose mieux.
class SlotWeather extends StatefulWidget {
  const SlotWeather({super.key, required this.repository, required this.type, required this.siteId, required this.from, required this.to, required this.onPick});

  final WeatherRepository repository;
  final String type, siteId;
  final DateTime from, to;
  final void Function(Slot slot) onPick;

  @override
  State<SlotWeather> createState() => _SlotWeatherState();
}

class _SlotWeatherState extends State<SlotWeather> {
  WeatherCheck? _check;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(SlotWeather old) {
    super.didUpdateWidget(old);
    // « Dès maintenant » avance à chaque affichage : on ne relit que si le créneau change vraiment.
    final moved = old.from.difference(widget.from).inMinutes.abs() >= 5 || old.to.difference(widget.to).inMinutes.abs() >= 5;
    if (moved || old.type != widget.type || old.siteId != widget.siteId) _load();
  }

  Future<void> _load() async {
    final (type, site, from) = (widget.type, widget.siteId, widget.from);
    try {
      final c = await widget.repository.check(type, site, from, widget.to);
      if (mounted && type == widget.type && site == widget.siteId && from.difference(widget.from).inMinutes.abs() < 5) setState(() => _check = c);
    } catch (_) {
      if (mounted) setState(() => _check = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _check;
    if (c == null || !c.known) return const SizedBox.shrink();
    final better = c.better;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: c.risks.isEmpty
          ? Row(children: [
              AppIcon(Icons.check_circle_rounded, size: 19, color: SafeLensColors.readable(SafeLensColors.teal, on: SafeLensColors.background)),
              const SizedBox(width: 8),
              Expanded(child: Text(tr('Météo : rien de gênant pour ce travail.'), style: TextStyle(color: SafeLensColors.muted))),
            ])
          : WorkWeather(c.risks,
              action: better == null
                  ? null
                  : OutlinedButton(
                      key: const Key('better-slot'),
                      onPressed: () => widget.onPick(better),
                      style: OutlinedButton.styleFrom(backgroundColor: SafeLensColors.card, foregroundColor: SafeLensColors.ink, minimumSize: const Size.fromHeight(48), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), side: isIos ? BorderSide.none : BorderSide(color: SafeLensColors.line)),
                      child: Text('${better.clear ? tr('Créneau sans risque') : tr('Créneau moins risqué')} : ${spanText(better.from, better.to)}', textAlign: TextAlign.center),
                    )),
    );
  }
}

/// Changer les horaires d'un permis pas encore commencé.
Future<Permit?> askReschedule(BuildContext context, Permit p, PermitsRepository repository) =>
    openSheet<Permit>(context, _RescheduleSheet(permit: p, repository: repository));

class _RescheduleSheet extends StatefulWidget {
  const _RescheduleSheet({required this.permit, required this.repository});
  final Permit permit;
  final PermitsRepository repository;

  @override
  State<_RescheduleSheet> createState() => _RescheduleSheetState();
}

class _RescheduleSheetState extends State<_RescheduleSheet> with FormRunner {
  late DateTime _from = widget.permit.startAt, _to = widget.permit.endAt;
  final _comment = TextEditingController();
  late final _weather = WeatherRepository(widget.repository.api);

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final now = DateTime.now();
    final d = await pickDateTime(context, initial: _from.isBefore(now) ? now : _from, first: now, last: now.add(const Duration(days: 60)));
    if (d == null || !mounted) return;
    setState(() {
      _to = d.add(_to.difference(_from));
      _from = d;
    });
  }

  Future<void> _send() async {
    Permit? next;
    final ok = await run(() async => next = await widget.repository.reschedule(widget.permit.id, _from, _to, _comment.text.trim()));
    if (ok && mounted) Navigator.pop(context, next);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.permit;
    final same = _from == p.startAt && _to == p.endAt;
    return SheetBody(title: tr('Changer les horaires'), hint: '${p.title}\n${tr('Prévu : {0}', [spanText(p.startAt, p.endAt)])}', children: [
      AppCard(
        key: const Key('move-start'),
        onTap: _pick,
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          SoftIcon(Icons.schedule_rounded, color: SafeLensColors.petrol, background: SafeLensColors.softPetrol, size: 22),
          const SizedBox(width: 12),
          Expanded(child: Text(spanText(_from, _to), style: const TextStyle(fontWeight: FontWeight.w700))),
          AppIcon(Icons.edit_calendar_rounded, color: SafeLensColors.muted),
        ]),
      ),
      SlotWeather(
        repository: _weather,
        type: p.type,
        siteId: p.siteId,
        from: _from,
        to: _to,
        onPick: (s) => setState(() {
          _from = s.from;
          _to = s.to;
        }),
      ),
      const SizedBox(height: 14),
      TextField(key: const Key('move-comment'), controller: _comment, maxLength: 500, textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(labelText: '${tr('Remarque')} (${tr('facultatif')})', counterText: '')),
      FormError(error),
      const SizedBox(height: 14),
      GradientButton(key: const Key('move-send'), label: tr('Enregistrer les horaires'), icon: Icons.check_rounded, busy: busy, onPressed: same ? null : _send),
    ]);
  }
}
