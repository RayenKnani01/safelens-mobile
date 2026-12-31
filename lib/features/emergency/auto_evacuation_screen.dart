import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/adaptive.dart';
import '../../core/api_client.dart';
import '../../core/forms.dart';
import '../../core/i18n.dart';
import '../../core/icons.dart';
import '../../core/live.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../incidents/incident.dart';
import '../incidents/incidents_repository.dart';
import '../sites/site.dart';
import '../sites/site_picker_screen.dart';
import 'emergency.dart';
import 'sos_screen.dart' show CallRow;

/// Le rapport montre un danger qui s'étend : le site va être évacué. La personne a quelques secondes pour l'empêcher.
/// Le serveur tient le compte à rebours : téléphone cassé ou sans réseau, l'évacuation part quand même.
class AutoEvacuationScreen extends StatefulWidget {
  const AutoEvacuationScreen({super.key, required this.repository, required this.incident, this.sites, this.mySites = const {}, this.showMap = true});

  final IncidentsRepository repository;
  final Incident incident;
  final SitesRepository? sites;
  final Set<String> mySites;

  /// false dans les tests (pas de tuiles réseau).
  final bool showMap;

  static final _asked = <String>{};

  /// S'ouvre une seule fois par rapport, par-dessus l'écran en cours. Rend le site choisi ici, s'il y en a un.
  static Future<Site?> show(BuildContext context, IncidentsRepository repository, Incident incident, {SitesRepository? sites, Set<String> mySites = const {}}) async {
    if (!(incident.evacuation?.waits ?? false) || !_asked.add(incident.id)) return null;
    return Navigator.of(context, rootNavigator: true)
        .push<Site>(appRoute((_) => AutoEvacuationScreen(repository: repository, incident: incident, sites: sites, mySites: mySites), modal: true));
  }

  @override
  State<AutoEvacuationScreen> createState() => _AutoEvacuationScreenState();
}

class _AutoEvacuationScreenState extends State<AutoEvacuationScreen> with FormRunner, LiveScreen {
  @override
  Live get live => widget.repository.api.live;
  @override
  Set<String> get liveTopics => const {'incidents'};
  @override
  void onLive() => _follow();

  late AutoEvacuation _e = widget.incident.evacuation!;
  late DateTime _at = DateTime.now().add(_e.left);
  late Duration _whole = _e.left;
  Timer? _tick;
  int? _last;
  Site? _site;
  bool _left = false;

  bool get _counting => _e.status == EvacuationStep.counting;
  Duration get _remaining => _at.difference(DateTime.now());
  int get _seconds => math.max(0, (_remaining.inMilliseconds / 1000).ceil());

  @override
  void initState() {
    super.initState();
    HapticFeedback.heavyImpact();
    SystemSound.play(SystemSoundType.alert);
    _tick = Timer.periodic(const Duration(milliseconds: 100), (_) => _beat());
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _beat() {
    if (!_counting || !mounted) return;
    final s = _seconds;
    if (s != _last) {
      _last = s;
      if (s > 0) s <= 5 ? HapticFeedback.heavyImpact() : HapticFeedback.selectionClick();
      if (s == 0) _follow(); // parti ? Le serveur le confirme, et l'alarme prend la suite
    }
    setState(() {});
  }

  Future<void> _follow() async {
    try {
      _apply(await widget.repository.get(widget.incident.id));
    } catch (_) {} // sans réseau, l'écran reste : il dit de sortir
  }

  void _apply(Incident i) {
    final e = i.evacuation;
    if (!mounted || _left) return;
    if (e == null || !e.waits) return _leave();
    setState(() {
      if (!_counting || e.siteId != _e.siteId) _whole = e.left;
      _e = e;
      _at = DateTime.now().add(e.left);
    });
  }

  /// L'alarme a pu s'ouvrir par-dessus : cet écran s'enlève de dessous.
  void _leave() {
    _left = true;
    final route = ModalRoute.of(context);
    final nav = Navigator.of(context);
    if (route == null || route.isCurrent) {
      nav.pop(_site);
    } else {
      nav.removeRoute(route);
    }
  }

  Future<void> _decide(String action, {String? siteId}) => run(() async {
        HapticFeedback.mediumImpact();
        try {
          _apply(await widget.repository.decideEvacuation(widget.incident.id, action, siteId: siteId));
        } on ApiException catch (e) {
          if (e.statusCode == 409) return _leave(); // partie pendant l'appui : l'alerte s'affiche
          rethrow;
        }
      });

  Future<void> _pickSite() async {
    final s = await Navigator.push<Site>(
        context,
        appRoute((_) => SitePickerScreen(
            repository: widget.sites ?? SitesRepository(widget.repository.api), lat: widget.incident.lat, lng: widget.incident.lng, selectedId: _e.siteId, mine: widget.mySites, showMap: widget.showMap)));
    if (s == null || !mounted || _left) return;
    _site = s;
    await _decide('site', siteId: s.id);
  }

  @override
  Widget build(BuildContext context) {
    final gone = _counting && _seconds == 0;
    final unknown = _e.siteId == null;
    const white = Colors.white;
    return PopScope(
      canPop: false, // le geste retour ne doit ni annuler, ni laisser croire que c'est annulé
      child: Scaffold(
        backgroundColor: emergencyRed,
        body: AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: math.max(0, box.maxHeight - 36)),
                  child: IntrinsicHeight(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Container(width: 48, height: 48, alignment: Alignment.center, decoration: const BoxDecoration(color: white, shape: BoxShape.circle), child: AppIcon(_e.kind.icon, size: 28, color: emergencyRed)),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(tr('Danger grave : {0}', [_e.kind.label.toLowerCase()]), style: const TextStyle(color: white, fontSize: 24, height: 1.15, letterSpacing: -0.3, fontWeight: FontWeight.w800)),
                            if (AppSettings.instance.lang != AppLang.ar) const ArabicLine('خطر جسيم', size: 20),
                          ]),
                        ),
                      ]),
                      const Spacer(),
                      const SizedBox(height: 20),
                      if (_counting) _countdown(gone) else _question(unknown),
                      const SizedBox(height: 20),
                      const Spacer(),
                      FormError(error),
                      if (error != null) const SizedBox(height: 12),
                      if (gone) ...[
                        CallRowsCard(site: _e.siteName),
                      ] else ...[
                        if (unknown)
                          _button(const Key('evacuation-site'), tr('Choisir le site'), Icons.map_rounded, _pickSite, filled: true)
                        else
                          _button(const Key('evacuate-now'), tr('Évacuer maintenant'), Icons.directions_run_rounded, () => _decide('now'), filled: true),
                        const SizedBox(height: 12),
                        _button(const Key('evacuation-cancel'), _counting ? tr('Pas de danger : annuler') : tr('Non, pas de danger'), Icons.close_rounded, () => _decide('cancel')),
                        if (_counting)
                          TextButton(
                            key: const Key('evacuation-other-site'),
                            onPressed: busy ? null : _pickSite,
                            style: TextButton.styleFrom(foregroundColor: white, minimumSize: const Size.fromHeight(52)),
                            child: Text(tr('Ce n’est pas ce site'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, decoration: TextDecoration.underline, decorationColor: white)),
                          ),
                      ],
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _countdown(bool gone) {
    final part = _whole.inMilliseconds <= 0 ? 0.0 : (_remaining.inMilliseconds / _whole.inMilliseconds).clamp(0.0, 1.0);
    return Column(children: [
      Text(gone ? tr('L’évacuation part') : tr('Évacuation dans'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w600)),
      const SizedBox(height: 16),
      Semantics(
        label: tr('{0} secondes avant l’évacuation', [_seconds]),
        excludeSemantics: true,
        child: SizedBox.square(
          dimension: 190,
          child: Stack(alignment: Alignment.center, children: [
            SizedBox.expand(child: CircularProgressIndicator(value: part, strokeWidth: 12, strokeCap: StrokeCap.round, color: Colors.white, backgroundColor: Colors.white.withValues(alpha: 0.25))),
            gone
                ? const Icon(Icons.directions_run_rounded, color: Colors.white, size: 92)
                : Text('$_seconds', textDirection: TextDirection.ltr, style: const TextStyle(color: Colors.white, fontSize: 92, height: 1, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()])),
          ]),
        ),
      ),
      const SizedBox(height: 18),
      Text(_e.siteName ?? '', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 22, height: 1.25, fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      Text(gone ? tr('Sortez du site par l’issue la plus proche.') : tr('Tout le monde sur le site recevra l’alarme et les issues à prendre.'),
          textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.35)),
      if (AppSettings.instance.lang != AppLang.ar) ...[
        const SizedBox(height: 8),
        ArabicLine(gone ? 'غادر الموقع من أقرب مخرج.' : 'سيتم إخلاء الموقع. ألغِ إن لم يكن هناك خطر.', size: 18, center: true),
      ],
    ]);
  }

  Widget _question(bool unknown) => Column(children: [
        Text(unknown ? tr('Quel site faut-il évacuer ?') : tr('Le danger est-il encore là ?'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 26, height: 1.2, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        Text(unknown ? tr('Le site n’a pas été reconnu : rien ne part sans votre réponse.') : tr('Ce rapport a plus de 10 minutes : rien ne part sans votre réponse. Site : {0}', [_e.siteName ?? '']),
            textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 17, height: 1.4)),
        if (AppSettings.instance.lang != AppLang.ar) ...[
          const SizedBox(height: 10),
          ArabicLine(unknown ? 'ما هو الموقع الذي يجب إخلاؤه؟' : 'هل ما زال الخطر موجودًا؟', size: 19, center: true),
        ],
      ]);

  Widget _button(Key key, String label, IconData icon, VoidCallback onTap, {bool filled = false}) => Semantics(
        button: true,
        child: Pressable(
          key: key,
          onTap: busy ? null : onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 64),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            decoration: BoxDecoration(
              color: filled ? Colors.white : Colors.black.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(isIos ? 999 : 16),
              border: filled ? null : Border.all(color: Colors.white.withValues(alpha: 0.7), width: 1.5),
            ),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              AppIcon(icon, color: filled ? emergencyRed : Colors.white, size: 26),
              const SizedBox(width: 12),
              Flexible(child: Text(label, textAlign: TextAlign.center, style: TextStyle(color: filled ? emergencyRed : Colors.white, fontSize: 19, height: 1.2, fontWeight: FontWeight.w800))),
            ]),
          ),
        ),
      );
}

/// Une ligne d'arabe sous le français ou l'anglais : dans une urgence, personne ne change la langue de son téléphone.
class ArabicLine extends StatelessWidget {
  const ArabicLine(this.text, {super.key, this.size = 18, this.height = 1.5, this.color = Colors.white, this.center = false});

  final String text;
  final double size, height;
  final Color color;
  final bool center;

  @override
  Widget build(BuildContext context) => Text(text,
      textDirection: TextDirection.rtl, locale: const Locale('ar'), textAlign: center ? TextAlign.center : TextAlign.start, style: TextStyle(color: color, fontSize: size, height: height, letterSpacing: 0, fontWeight: FontWeight.w700));
}

/// Secours à appeler pendant que l'évacuation part.
class CallRowsCard extends StatelessWidget {
  const CallRowsCard({super.key, this.site});

  final String? site;

  @override
  Widget build(BuildContext context) => AppGroup(children: [for (final n in nationalNumbers.take(2)) CallRow(number: n.number, label: tr(n.label), icon: n.icon)]);
}

/// Danger grave, sans réseau : le téléphone ne peut prévenir personne, il le dit clairement.
class OfflineDangerCard extends StatelessWidget {
  const OfflineDangerCard({super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: emergencyRed, borderRadius: BorderRadius.circular(SafeLensRadius.card)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Danger grave, et pas de réseau'), style: const TextStyle(color: Colors.white, fontSize: 19, height: 1.2, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(tr('Personne n’est prévenu. Déclenchez l’alarme du site et faites sortir tout le monde.'), style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.35)),
              if (AppSettings.instance.lang != AppLang.ar) const ArabicLine('لم يتم تنبيه أحد. شغّل إنذار الموقع وأخرج الجميع.', size: 17),
            ]),
          ),
          const SizedBox(height: 10),
          const CallRowsCard(),
        ]),
      );
}
