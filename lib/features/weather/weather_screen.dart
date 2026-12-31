import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/i18n.dart';
import '../../core/live.dart';
import '../../core/icons.dart';
import '../../core/motion.dart';
import '../../core/sheets.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../permits/permit.dart' show hourText, dayText, number;
import 'weather.dart';
import 'weather_widgets.dart';

/// Météo d'un site : maintenant, ce qu'il faut faire aujourd'hui, heure par heure, puis les jours suivants.
class WeatherScreen extends StatefulWidget {
  const WeatherScreen({super.key, required this.repository, this.siteId, this.mySites = const {}});

  final WeatherRepository repository;
  final String? siteId;
  final Set<String> mySites;

  @override
  State<WeatherScreen> createState() => _WeatherScreenState();
}

class _WeatherScreenState extends State<WeatherScreen> with LiveScreen {
  @override
  Live get live => widget.repository.api.live;
  @override
  Set<String> get liveTopics => const {'weather'};
  @override
  void onLive() => _load();

  late String? _id = widget.siteId;
  List<SiteWeather> _sites = const [];
  WeatherInfo<SiteWeather>? _info;
  String? _error;
  int _day = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final all = await widget.repository.sites();
      final id = _id ?? siteToWatch(all.data, widget.mySites)?.siteId;
      if (mounted) setState(() => _sites = all.data);
      if (id == null) throw ApiException(tr('La météo n’est pas encore disponible.'));
      final one = await widget.repository.site(id);
      if (!mounted || (_id ?? id) != id) return;
      setState(() {
        _id = id;
        _info = one;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  void _show(String id) {
    setState(() {
      _id = id;
      _info = null;
      _error = null;
      _day = 0;
    });
    _load();
  }

  Future<void> _others() async {
    final id = await showAppSheet<String>(
      context,
      (ctx) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 20, 16, 24), children: [
        Text(tr('Choisir le site'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        const SizedBox(height: 14),
        for (final s in [..._sites]..sort((a, b) => b.today - a.today))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AppCard(
              key: Key('site-${s.siteId}'),
              onTap: () => Navigator.pop(ctx, s.siteId),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: [
                Expanded(child: Text(s.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                if (s.today > 0) ...[const SizedBox(width: 8), LevelChip(s.today)],
                const SizedBox(width: 10),
                Text('${(s.now?.temp ?? s.days.firstOrNull?.tempMax ?? 0).round()}°', style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
      ]),
    );
    if (id != null) _show(id);
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final s = info?.data;
    final own = _sites.where((x) => widget.mySites.contains(x.siteId) || x.siteId == _id).toList();
    return Scaffold(
      body: RefreshIndicator.adaptive(
        onRefresh: _load,
        color: SafeLensColors.orange,
        edgeOffset: 160,
        child: CustomScrollView(slivers: [
          PhotoAppBar(title: tr('Météo du site'), subtitle: s?.name ?? own.where((x) => x.siteId == _id).firstOrNull?.name ?? tr('Chargement…'), photo: Photos.dunes),
          if (_sites.length > 1)
            SliverToBoxAdapter(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 10, 8, 0),
                child: Row(children: [
                  for (final x in own)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(key: Key('tab-${x.siteId}'), label: Text(x.name), selected: x.siteId == _id, onSelected: (_) => _show(x.siteId), showCheckmark: false),
                    ),
                  ActionChip(key: const Key('other-sites'), label: Text(tr('Autres sites')), onPressed: _others),
                ]),
              ),
            ),
          if (s == null && _error != null)
            SliverToBoxAdapter(child: EmptyState(icon: Icons.wifi_off_rounded, text: _error!, photo: Photos.dunes, action: tr('Réessayer'), onAction: _load))
          else if (s == null)
            const SliverToBoxAdapter(child: SkeletonList(count: 4, height: 110))
          else
            SliverPadding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), sliver: SliverList.list(children: _content(info!, s))),
        ]),
      ),
    );
  }

  List<Widget> _content(WeatherInfo<SiteWeather> info, SiteWeather s) {
    final day = s.days.elementAtOrNull(_day) ?? s.days.firstOrNull;
    final now = s.now;
    final hours = day == null ? const <HourWeather>[] : s.hours.where((h) => sameDay(h.at, day.day) && (h.at.hour >= 5 || h.level > 0 || sameDay(h.at, DateTime.now()))).toList(); // la nuit calme des jours suivants est passée
    return [
      if (info.replay != null) _Banner(Icons.replay_rounded, tr('Essai : météo du {0}, affichée comme si c’était aujourd’hui.', [dayText(DateTime.parse(info.replay!))]), SafeLensColors.softPetrol, SafeLensColors.ink),
      if (info.old)
        _Banner(Icons.wifi_off_rounded, tr('Prévision trop ancienne : fiez-vous à la météo sur place.'), SafeLensColors.softRed, SafeLensColors.readable(SafeLensColors.red, on: SafeLensColors.softRed)),
      if (now != null && !info.old) _Now(now),
      const SizedBox(height: 12),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final (i, d) in s.days.indexed)
            Padding(padding: const EdgeInsetsDirectional.only(end: 8), child: _DayTab(key: Key('day-$i'), day: d, selected: identical(d, day), onTap: () => setState(() => _day = i))),
        ]),
      ),
      const SizedBox(height: 12),
      if (day != null && day.episodes.isEmpty)
        AppCard(
          child: Row(children: [
            SoftIcon(Icons.check_circle_rounded, color: SafeLensColors.teal, background: SafeLensColors.softTeal, size: 24),
            const SizedBox(width: 12),
            Expanded(child: Text(tr('Rien à signaler : ni forte chaleur, ni vent, ni sable.'), style: const TextStyle(fontWeight: FontWeight.w600, height: 1.4))),
          ]),
        ),
      for (final e in day?.episodes ?? const <Episode>[]) Padding(padding: const EdgeInsets.only(bottom: 12), child: _EpisodeCard(e)),
      if (hours.isNotEmpty) ...[
        if (day!.episodes.isEmpty) const SizedBox(height: 12),
        AppCard(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: SectionTitle(tr('Heure par heure'))),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(children: [for (final h in hours) _HourColumn(h)]),
            ),
          ]),
        ),
      ],
      const SizedBox(height: 14),
      Text(
        '${tr('C’est une prévision : le responsable du site décide. La limite de vent d’une grue ou d’une nacelle est celle de son constructeur, si elle est plus basse que {0} km/h.', [info.windLimit])}'
        '\n${tr('Données Open-Meteo.com et CAMS (CC BY 4.0)')}${info.updatedAt == null ? '' : ' · ${tr('mise à jour {0}', ['${dayText(info.updatedAt!)} ${hourText(info.updatedAt!)}'])}'}',
        style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5, height: 1.5),
      ),
    ];
  }
}

class _Banner extends StatelessWidget {
  const _Banner(this.icon, this.text, this.back, this.color);
  final IconData icon;
  final String text;
  final Color back, color;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: back, borderRadius: BorderRadius.circular(SafeLensRadius.card)),
        child: Row(children: [AppIcon(icon, size: 20, color: color), const SizedBox(width: 10), Expanded(child: Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w600, height: 1.35)))]),
      );
}

class _Now extends StatelessWidget {
  const _Now(this.h);
  final HourWeather h;

  @override
  Widget build(BuildContext context) {
    final v = h.visibility;
    Widget fact(IconData icon, String label, String value) => Expanded(
          child: Column(children: [
            AppIcon(icon, size: 20, color: SafeLensColors.muted),
            const SizedBox(height: 4),
            Text(value, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(label, textAlign: TextAlign.center, style: TextStyle(color: SafeLensColors.muted, fontSize: 12)),
          ]),
        );
    return AppCard(
      child: Column(children: [
        Row(children: [
          Text('${h.temp.round()}°', style: const TextStyle(fontSize: 52, height: 1.05, fontWeight: FontWeight.w700)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Maintenant'), style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(tr('Ressenti {0} °C à l’ombre', [number(h.feels)]), style: TextStyle(color: SafeLensColors.muted, fontSize: 13)),
            ]),
          ),
          Flexible(child: LevelChip(h.level, icon: h.level > 0 ? h.worst.icon : null)),
        ]),
        const SizedBox(height: 14),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          fact(Icons.air_rounded, tr('Rafales'), tr('{0} km/h', [h.gust.round()])),
          fact(Icons.water_drop_outlined, tr('Humidité'), '${h.humidity} %'),
          fact(Icons.grain_rounded, tr('Visibilité'), v == null || v >= 10 ? tr('Bonne') : tr('{0} km', [number(v)])),
        ]),
      ]),
    );
  }
}

class _DayTab extends StatelessWidget {
  const _DayTab({super.key, required this.day, required this.selected, required this.onTap});
  final DayWeather day;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = levelTone(day.level);
    return Semantics(
      button: true,
      selected: selected,
      child: Pressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 94),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: tone.back, borderRadius: BorderRadius.circular(16), border: Border.all(color: selected ? SafeLensColors.ink : Colors.transparent, width: 2.5)),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(dayName(day.day), style: TextStyle(color: tone.text, fontSize: 12.5, fontWeight: FontWeight.w600)),
            Text('${day.tempMax.round()}°', style: TextStyle(color: tone.text, fontSize: 21, height: 1.25, fontWeight: FontWeight.w700)),
            Text(day.level == 0 ? tr('Calme') : levelLabel(day.level), style: TextStyle(color: tone.text, fontSize: 12)),
          ]),
        ),
      ),
    );
  }
}

class _EpisodeCard extends StatelessWidget {
  const _EpisodeCard(this.e);
  final Episode e;

  @override
  Widget build(BuildContext context) {
    final tone = levelTone(e.level);
    return AppCard(
      key: Key('episode-${e.hazard.name}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: tone.back, borderRadius: BorderRadius.circular(13)),
            child: AppIcon(e.hazard.icon, color: tone.text, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${e.title} ${span(e.from, e.to)}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, height: 1.3)),
              Text(e.peakText, style: TextStyle(color: SafeLensColors.muted, fontSize: 13.5)),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        for (final a in e.advice)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.only(top: 3), child: AppIcon(Icons.check_rounded, size: 16, color: SafeLensColors.readable(SafeLensColors.teal))),
              const SizedBox(width: 8),
              Expanded(child: Text(a, style: const TextStyle(height: 1.4))),
            ]),
          ),
      ]),
    );
  }
}

class _HourColumn extends StatelessWidget {
  const _HourColumn(this.h);
  final HourWeather h;

  @override
  Widget build(BuildContext context) {
    final tone = levelTone(h.level);
    return Semantics(
      label: '${hourOf(h.at)}, ${h.temp.round()}°, ${levelLabel(h.level)}',
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minWidth: 50),
        margin: const EdgeInsets.symmetric(horizontal: 2),
        child: Column(children: [
          Text(hourOf(h.at), style: TextStyle(color: SafeLensColors.muted, fontSize: 12)),
          const SizedBox(height: 6),
          Text('${h.temp.round()}°', style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: tone.back, borderRadius: BorderRadius.circular(12)),
            // Une case vide ressemble à une image qui n'a pas chargé : « rien à signaler » se voit aussi.
            child: AppIcon(h.level == 0 ? Icons.check_rounded : h.worst.icon, size: h.level == 0 ? 18 : 21, color: tone.text),
          ),
          const SizedBox(height: 6),
          Text('${h.gust.round()}', style: TextStyle(color: h.levels[Hazard.wind]! > 0 ? SafeLensColors.ink : SafeLensColors.muted, fontSize: 12, fontWeight: h.levels[Hazard.wind]! > 0 ? FontWeight.w700 : FontWeight.w500)),
          Text('km/h', style: TextStyle(color: SafeLensColors.muted, fontSize: 10)),
        ]),
      ),
    );
  }
}
