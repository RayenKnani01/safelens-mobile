import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../../core/adaptive.dart';
import '../../core/icons.dart';

import '../../core/forms.dart';
import '../../core/i18n.dart';
import '../../core/motion.dart';
import '../../core/success.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../sites/site.dart';
import '../sites/site_picker_screen.dart';
import '../sites/zone_chips.dart';
import '../weather/weather.dart';
import '../weather/weather_widgets.dart';
import 'permit.dart';

/// Demander un permis : le type d'abord, puis où, quand et avec qui.
class PermitFormScreen extends StatefulWidget {
  const PermitFormScreen({super.key, required this.repository, required this.sites, this.mySites = const {}, this.showMap = true});

  final PermitsRepository repository;
  final SitesRepository sites;
  final Set<String> mySites;
  final bool showMap;

  @override
  State<PermitFormScreen> createState() => _PermitFormScreenState();
}

class _PermitFormScreenState extends State<PermitFormScreen> with FormRunner {
  /// Un second envoi après une coupure ne crée pas un deuxième permis.
  final _uuid = const Uuid().v4();
  final _title = TextEditingController();
  final _place = TextEditingController();
  final _worker = TextEditingController();
  final _company = TextEditingController();
  final _isolations = TextEditingController();
  final _extra = TextEditingController();
  final List<String> _workers = [];
  List<PermitRule>? _rules;
  int _maxHours = 12;
  String? _loadError;
  PermitRule? _rule;
  Site? _site;
  String? _zone;
  DateTime? _start; // null : tout de suite
  int _hours = 4;
  late final _weather = WeatherRepository(widget.repository.api);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_title, _place, _worker, _company, _isolations, _extra]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final r = await widget.repository.rules();
      final sites = await widget.sites.list().catchError((_) => <Site>[]);
      if (!mounted) return;
      setState(() {
        _rules = r.types;
        _maxHours = r.maxHours;
        _site ??= siteToSuggest(sites, widget.mySites);
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = errorText(e));
    }
  }

  Future<void> _pickSite() async {
    final s = await Navigator.push<Site>(
      context,
      appRoute((_) => SitePickerScreen(repository: widget.sites, selectedId: _site?.id, mine: widget.mySites, showMap: widget.showMap)),
    );
    if (s == null || !mounted) return;
    setState(() {
      if (!s.zones.any((z) => z.id == _zone)) _zone = null;
      _site = s;
    });
  }

  Future<void> _pickStart() async {
    final now = DateTime.now();
    final d = await pickDateTime(context, initial: _start ?? now, first: now, last: now.add(const Duration(days: 60)));
    if (d != null && mounted) setState(() => _start = d);
  }

  void _addWorker() {
    final names = _worker.text.split(RegExp(r'[,;\n،]')).map((w) => w.trim()).where((w) => w.isNotEmpty && !_workers.contains(w)).toList();
    setState(() {
      _workers.addAll(names);
      _worker.clear();
    });
  }

  String? get _missing {
    final m = [
      if (_rule == null) tr('le type de travail'),
      if (_title.text.trim().length < 5) tr('le travail à faire'),
      if (_site == null) tr('le site'),
      if (_place.text.trim().length < 2) tr('le lieu exact'),
      if (_workers.isEmpty && _worker.text.trim().isEmpty) tr('les intervenants'),
      if (_rule?.isolation == true && _isolations.text.trim().isEmpty) tr('les consignations'),
    ];
    return m.isEmpty ? null : tr('Il manque : {0}.', [m.join(AppSettings.instance.lang == AppLang.ar ? '، ' : ', ')]);
  }

  Future<void> _send() async {
    _addWorker();
    Permit? created;
    final ok = await run(() async {
      final start = _start ?? DateTime.now();
      final extra = _extra.text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
      created = await widget.repository.create({
        'type': _rule!.type,
        'title': _title.text.trim(),
        'siteId': _site!.id,
        if (_zone != null) 'zoneId': _zone,
        'place': _place.text.trim(),
        'startAt': start.toUtc().toIso8601String(),
        'endAt': start.add(Duration(hours: _hours)).toUtc().toIso8601String(),
        'workers': _workers,
        if (_company.text.trim().isNotEmpty) 'company': _company.text.trim(),
        if (_isolations.text.trim().isNotEmpty) 'isolations': _isolations.text.trim(),
        if (extra.isNotEmpty) 'extraChecks': extra,
        'clientUuid': _uuid,
      });
    });
    if (!ok || !mounted) return;
    await showSuccess(context, title: tr('Permis demandé'), subtitle: tr('Le superviseur est prévenu.'));
    if (mounted) Navigator.pop(context, created);
  }

  @override
  Widget build(BuildContext context) {
    final rules = _rules;
    return Scaffold(
      appBar: TopBar(title: tr('Demander un permis')),
      body: rules == null
          ? (_loadError == null
              ? const SkeletonList(count: 5)
              : EmptyState(icon: Icons.wifi_off_rounded, text: _loadError!, photo: Photos.platform, action: tr('Réessayer'), onAction: _load))
          : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
              _Title(tr('Quel travail ?')),
              for (final r in rules) _TypeRow(rule: r, selected: r.type == _rule?.type, collapsed: _rule != null && r.type != _rule!.type, onTap: () => setState(() => _rule = _rule?.type == r.type ? null : r)),
              if (_rule != null) ..._details(_rule!),
              FormError(error),
            ]),
      bottomNavigationBar: _rule == null
          ? null
          : BottomActions(child: SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (_missing != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_missing!, textAlign: TextAlign.center, style: TextStyle(color: SafeLensColors.muted, fontSize: 13))),
                GradientButton(key: const Key('send-permit'), label: tr('Envoyer la demande'), icon: Icons.send_rounded, busy: busy, onPressed: _missing == null ? _send : null),
              ]),
            )),
    );
  }

  List<Widget> _details(PermitRule rule) {
    final start = _start ?? DateTime.now();
    final end = start.add(Duration(hours: _hours));
    return [
      const SizedBox(height: 4),
      Wrap(spacing: 8, runSpacing: 6, children: [
        _Tag(Icons.draw_rounded, rule.hseApproval ? tr('Superviseur puis HSE') : tr('Signature du superviseur')),
        if (rule.gasTest) _Tag(Icons.air_rounded, tr('Mesure de gaz')),
        if (rule.isolation) _Tag(Icons.lock_rounded, tr('Consignation')),
      ]),
      _Title(tr('Où ?')),
      AppCard(
        key: const Key('pick-site'),
        onTap: _pickSite,
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          SoftIcon(_site?.kind.icon ?? Icons.map_rounded, color: _site?.kind.color ?? SafeLensColors.petrol, background: (_site?.kind.color ?? SafeLensColors.petrol).withValues(alpha: 0.12), size: 22),
          const SizedBox(width: 12),
          Expanded(child: Text(_site?.name ?? tr('Choisir le site'), style: const TextStyle(fontWeight: FontWeight.w700))),
          AppIcon(Icons.chevron_right_rounded, color: SafeLensColors.muted),
        ]),
      ),
      if (_site != null && _site!.zones.isNotEmpty) ...[
        const SizedBox(height: 14),
        ZoneChips(zones: _site!.zones, value: _zone, onChanged: (id) => setState(() => _zone = id)),
      ],
      const SizedBox(height: 12),
      _field('place', _place, tr('Lieu exact'), hint: tr('Séparateur S-201, rack R-4…'), max: 120),
      _field('title', _title, tr('Travail à faire'), hint: tr('Soudure du support de la ligne 6 pouces'), max: 150),
      if (rule.isolation) _field('isolations', _isolations, tr('Consignations'), hint: tr('Vannes, disjoncteurs et cadenas'), lines: 2, max: 1000),
      _Title(tr('Quand ?')),
      AppCard(
        key: const Key('pick-start'),
        onTap: _pickStart,
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          SoftIcon(Icons.schedule_rounded, color: SafeLensColors.petrol, background: SafeLensColors.softPetrol, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_start == null ? tr('Dès maintenant') : '${dayText(start)}, ${hourText(start)}', style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(tr('Fin prévue à {0}', [end.day == start.day ? hourText(end) : '${hourText(end)} (${dayText(end)})']), style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5)),
            ]),
          ),
          AppIcon(Icons.edit_calendar_rounded, color: SafeLensColors.muted),
        ]),
      ),
      const SizedBox(height: 10),
      AppSegmented<int>(
        segments: {for (final h in {2, 4, 8, _maxHours}) h: tr('{0} h', [h])},
        value: _hours,
        onChanged: (h) => setState(() => _hours = h),
      ),
      if (_site != null)
        SlotWeather(
          repository: _weather,
          type: rule.type,
          siteId: _site!.id,
          from: start,
          to: end,
          onPick: (s) => setState(() => _start = s.from),
        ),
      _Title(tr('Avec qui ?')),
      Text(tr('Vous êtes le responsable des travaux. Ajoutez les personnes qui entrent dans la zone.'), style: TextStyle(color: SafeLensColors.muted, height: 1.4)),
      const SizedBox(height: 10),
      if (_workers.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Wrap(spacing: 8, runSpacing: 4, children: [
            for (final w in _workers) InputChip(key: Key('worker-$w'), label: Text(w), onDeleted: () => setState(() => _workers.remove(w))),
          ]),
        ),
      Row(children: [
        Expanded(
          child: TextField(
            key: const Key('worker'),
            controller: _worker,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            maxLength: 80,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _addWorker(),
            decoration: InputDecoration(labelText: tr('Nom d’un intervenant'), counterText: ''),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filledTonal(key: const Key('add-worker'), tooltip: tr('Ajouter'), onPressed: _worker.text.trim().isEmpty ? null : _addWorker, icon: const AppIcon(Icons.person_add_alt_1_rounded)),
      ]),
      const SizedBox(height: 12),
      _field('company', _company, '${tr('Entreprise extérieure')} (${tr('facultatif')})', max: 120),
      _field('extra', _extra, '${tr('Précautions en plus, une par ligne')} (${tr('facultatif')})', lines: 2, max: 900),
    ];
  }

  Widget _field(String key, TextEditingController c, String label, {String? hint, int lines = 1, required int max}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          key: Key(key),
          controller: c,
          minLines: lines,
          maxLines: lines == 1 ? 1 : 5,
          maxLength: max,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: label, hintText: hint, counterText: '', alignLabelWithHint: lines > 1),
        ),
      );
}

class _Title extends StatelessWidget {
  const _Title(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.fromLTRB(2, 18, 2, 10), child: SectionTitle(text));
}

class _Tag extends StatelessWidget {
  const _Tag(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: SafeLensColors.softPetrol, borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          AppIcon(icon, size: 15, color: SafeLensColors.petrol),
          const SizedBox(width: 6),
          Flexible(child: Text(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: SafeLensColors.ink))),
        ]),
      );
}

/// Un type de travail ; une fois choisi, les autres se replient.
class _TypeRow extends StatelessWidget {
  const _TypeRow({required this.rule, required this.selected, required this.collapsed, required this.onTap});
  final PermitRule rule;
  final bool selected, collapsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AnimatedSize(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: collapsed
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Semantics(
                  button: true,
                  selected: selected,
                  child: AppCard(
                    key: Key('type-${rule.type}'),
                    onTap: onTap,
                    padding: const EdgeInsets.all(14),
                    child: Row(children: [
                      SoftIcon(permitIcon(rule.type), color: SafeLensColors.orange, background: SafeLensColors.softOrange, size: 24),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(permitTypeLabel(rule.type), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                          Text(rule.hint, style: TextStyle(color: SafeLensColors.muted, fontSize: 13, height: 1.35)),
                        ]),
                      ),
                      selected
                          ? Text(tr('Changer'), style: TextStyle(color: SafeLensColors.petrol, fontWeight: FontWeight.w700, fontSize: 13))
                          : AppIcon(Icons.chevron_right_rounded, color: SafeLensColors.muted),
                    ]),
                  ),
                ),
              ),
      );
}
