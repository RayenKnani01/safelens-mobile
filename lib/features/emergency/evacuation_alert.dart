import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/device.dart';
import '../../core/forms.dart';
import '../../core/i18n.dart';
import '../../core/icons.dart';
import '../../core/motion.dart';
import '../../core/sheets.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../sites/site_board.dart';
import '../sites/site_plan.dart';
import 'auto_evacuation_screen.dart' show ArabicLine;
import 'emergency.dart';

const _exitGreen = Color(0xFF00843D);

/// Grand bouton de réponse à l'appel, utilisable avec des gants.
class AnswerButton extends StatelessWidget {
  const AnswerButton(this.status, {super.key, required this.label, required this.color, required this.onTap, this.ink = Colors.white, this.compact = false});

  final PersonStatus status;
  final String label;
  final Color color, ink;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: Pressable(
          onTap: onTap,
          child: Container(
            constraints: BoxConstraints(minHeight: compact ? 58 : 66),
            padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 18, vertical: compact ? 8 : 12),
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(isIos ? 999 : 16)),
            child: Row(children: [
              AppIcon(status.icon, color: ink, size: compact ? 22 : 26),
              SizedBox(width: compact ? 10 : 14),
              Expanded(child: Text(label, style: TextStyle(color: ink, fontSize: compact ? 17 : 19, height: 1.15, fontWeight: FontWeight.w700))),
            ]),
          ),
        ),
      );
}

/// Il faut sortir : l'alarme sonne, et le plan montre par où. L'écran reste jusqu'à la réponse.
class EvacuationAlert extends StatefulWidget {
  const EvacuationAlert({super.key, required this.emergency, required this.plan, required this.boards, required this.busy, required this.error, required this.onAnswer, required this.onDetails});

  final Emergency emergency;
  final SitePlan? plan;
  final SiteBoardRepository boards;
  final bool busy;
  final String? error;
  final ValueChanged<PersonStatus> onAnswer;
  final VoidCallback onDetails;

  @override
  State<EvacuationAlert> createState() => _EvacuationAlertState();
}

class _EvacuationAlertState extends State<EvacuationAlert> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final _beat = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  Timer? _shake;
  bool _muted = false;
  PlanMarker? _focus;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ring();
    _shake = Timer.periodic(const Duration(seconds: 2), (_) => _muted ? null : HapticFeedback.vibrate());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Motion.loops(context) ? _beat.repeat(reverse: true) : _beat.stop();
  }

  /// Les issues ont changé : le son revient, même coupé.
  @override
  void didUpdateWidget(EvacuationAlert old) {
    super.didUpdateWidget(old);
    if (old.emergency.sameExits(widget.emergency) && old.emergency.drill == widget.emergency.drill) return;
    _focus = null;
    _muted = false;
    _ring();
  }

  /// L'iPhone coupe le son quand on quitte l'application : il reprend au retour.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_muted) _ring();
  }

  void _ring() => Device.alarm(widget.emergency.drill ? 'assets/sounds/drill.mp3' : 'assets/sounds/evacuation.mp3');

  void _toggleSound() {
    setState(() => _muted = !_muted);
    _muted ? Device.alarmStop() : _ring();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _shake?.cancel();
    _beat.dispose();
    Device.alarmStop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.emergency, plan = widget.plan;
    final exits = plan?.exits ?? const <PlanMarker>[];
    final good = exits.where((m) => !e.avoids(m)).toList(), bad = exits.where(e.avoids).toList();
    final meeting = {if (e.assemblyPoint.isNotEmpty) e.assemblyPoint, if (e.assemblyPoint.isEmpty) ...?plan?.markers.where((m) => m.kind == MarkerKind.assembly && m.label.isNotEmpty).map((m) => m.label)};
    // Le geste retour ne ferme pas l'alerte par erreur : il montre l'appel.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) => popped ? null : widget.onDetails(),
      child: Scaffold(
      backgroundColor: e.tone,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: SafeArea(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _head(e),
            Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 12),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(color: SafeLensColors.card, borderRadius: BorderRadius.circular(20)),
                // Le plan prend sa place exacte ; ce qui reste va aux consignes.
                child: LayoutBuilder(builder: (context, box) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (plan != null && exits.isNotEmpty)
                    SizedBox(
                      height: math.min(box.maxWidth * plan.size.height / plan.size.width, box.maxHeight * 0.56),
                      child: EscapeMap(key: const Key('escape-map'), repository: widget.boards, plan: plan, avoids: e.avoids, focus: _focus),
                    ),
                  Expanded(
                    child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 12), children: [
                      Text(
                        good.isEmpty ? tr('Sortez par l’issue la plus proche, sans courir.') : good.length == 1 ? tr('Prenez cette issue') : tr('Prenez l’issue la plus proche de vous'),
                        style: TextStyle(fontSize: good.isEmpty ? 21 : 17, height: 1.3, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 10),
                      Wrap(spacing: 8, runSpacing: 8, children: [for (final m in good) _exit(m)]),
                      if (bad.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _line(const PlanSign(MarkerKind.exit, size: 26, barred: true), tr('N’utilisez pas : {0}', [bad.map((m) => m.label.isEmpty ? tr('l’issue barrée') : m.label).join(', ')]), SafeLensColors.readable(const Color(0xFFC1121F))),
                      ],
                      if (meeting.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _line(const PlanSign(MarkerKind.assembly, size: 26), tr('Puis rejoignez : {0}', [meeting.join(tr(' ou '))]), SafeLensColors.ink),
                      ],
                      FormError(widget.error),
                    ]),
                  ),
                ])),
              ),
            ),
            _answers(),
          ]),
        ),
      ),
    ));
  }

  Widget _head(Emergency e) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 8, 8, 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ScaleTransition(
            scale: Tween(begin: 0.94, end: 1.08).animate(CurvedAnimation(parent: _beat, curve: Curves.easeInOut)),
            child: Container(width: 48, height: 48, alignment: Alignment.center, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle), child: Icon(Icons.directions_run_rounded, size: 30, color: e.tone)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Semantics(
                liveRegion: true,
                child: Text(e.drill ? tr('Exercice : évacuez') : tr('Évacuez maintenant'), style: const TextStyle(color: Colors.white, fontSize: 27, height: 1.1, letterSpacing: -0.4, fontWeight: FontWeight.w800)),
              ),
              if (AppSettings.instance.lang != AppLang.ar) ArabicLine(e.drill ? 'تمرين: أخلوا المكان' : 'أخلوا المكان الآن', size: 21, height: 1.25),
              const SizedBox(height: 2),
              Text([e.siteName, if (e.kind != EmergencyKind.unknown) e.kind.label].join(' · '), style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.3, fontWeight: FontWeight.w600)),
              if (e.message.isNotEmpty) Text(e.message, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.3)),
            ]),
          ),
          IconButton(
            key: const Key('alarm-sound'),
            tooltip: _muted ? tr('Remettre le son') : tr('Couper le son'),
            onPressed: _toggleSound,
            iconSize: 28,
            constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
            icon: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, color: Colors.white),
          ),
        ]),
      );

  /// Toucher une issue l'agrandit sur le plan.
  Widget _exit(PlanMarker m) {
    final on = _focus == m;
    return Semantics(
      button: true,
      selected: on,
      child: Pressable(
        key: Key('exit-${m.label}'),
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _focus = on ? null : m);
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.fromLTRB(8, 6, 14, 6),
          decoration: BoxDecoration(color: on ? const Color(0xFF00632E) : _exitGreen, borderRadius: BorderRadius.circular(isIos ? 999 : 14)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const PlanSign(MarkerKind.exit, size: 32),
            const SizedBox(width: 10),
            Flexible(child: Text(m.label.isEmpty ? tr('Issue de secours') : m.label, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700))),
          ]),
        ),
      ),
    );
  }

  Widget _line(Widget sign, String text, Color color) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        sign,
        const SizedBox(width: 10),
        Expanded(child: Padding(padding: const EdgeInsets.only(top: 2), child: Text(text, style: TextStyle(color: color, fontSize: 16, height: 1.35, fontWeight: FontWeight.w700)))),
      ]);

  Widget _answers() {
    const quiet = TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600);
    VoidCallback? say(PersonStatus s) => widget.busy ? null : () => widget.onAnswer(s);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Column(children: [
        AnswerButton(PersonStatus.safe, key: const Key('answer-safe'), label: tr('Je suis sorti, en sécurité'), color: safeGreen, onTap: say(PersonStatus.safe)),
        const SizedBox(height: 8),
        // Blanc : rouge sur rouge ne se verrait pas.
        AnswerButton(PersonStatus.help, key: const Key('answer-help'), label: tr('J’ai besoin d’aide'), color: Colors.white, ink: const Color(0xFFB4162F), onTap: say(PersonStatus.help), compact: true),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Flexible(child: TextButton(key: const Key('answer-away'), onPressed: say(PersonStatus.away), child: Text(tr('Je ne suis pas sur le site'), style: quiet))),
          Flexible(child: TextButton(key: const Key('alert-details'), onPressed: widget.onDetails, child: Text(tr('Voir l’appel'), style: quiet))),
        ]),
      ]),
    );
  }
}

/// Un responsable barre les issues trop proches du danger. Toutes sont ouvertes au départ ; il en reste toujours une.
class ExitPicker extends StatelessWidget {
  const ExitPicker({super.key, required this.boards, required this.plan, required this.avoid, required this.onChanged});

  final SiteBoardRepository boards;
  final SitePlan plan;
  final List<Offset> avoid;
  final ValueChanged<List<Offset>> onChanged;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('Touchez une issue trop proche du danger : personne n’y sera envoyé.'), style: TextStyle(color: SafeLensColors.muted, height: 1.35)),
        const SizedBox(height: 10),
        ClipRRect(borderRadius: BorderRadius.circular(16), child: SizedBox(height: 190, child: EscapeMap(repository: boards, plan: plan, avoids: (m) => avoid.contains(m.at)))),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final (i, m) in plan.exits.indexed)
            FilterChip(
              key: Key('avoid-$i'),
              avatar: PlanSign(MarkerKind.exit, size: 22, barred: avoid.contains(m.at)),
              label: Text(m.label.isEmpty ? '${tr('Issue de secours')} ${i + 1}' : m.label, style: TextStyle(decoration: avoid.contains(m.at) ? TextDecoration.lineThrough : null)),
              selected: avoid.contains(m.at),
              showCheckmark: false,
              onSelected: !avoid.contains(m.at) && avoid.length == plan.exits.length - 1
                  ? null
                  : (on) {
                      HapticFeedback.selectionClick();
                      onChanged(on ? [...avoid, m.at] : [for (final a in avoid) if (a != m.at) a]);
                    },
            ),
        ]),
      ]);
}

/// Lancer une évacuation ou un exercice. Le bouton est prêt tout de suite : le plan arrive ensuite.
class EvacuateSheet extends StatefulWidget {
  const EvacuateSheet({super.key, required this.boards, required this.siteId, required this.siteName, required this.drill, required this.onStart});

  final SiteBoardRepository boards;
  final String siteId, siteName;
  final bool drill;
  final Future<Emergency> Function(List<Offset> avoid) onStart;

  @override
  State<EvacuateSheet> createState() => _EvacuateSheetState();
}

class _EvacuateSheetState extends State<EvacuateSheet> with FormRunner {
  SitePlan? _plan;
  List<Offset> _avoid = const [];

  @override
  void initState() {
    super.initState();
    widget.boards.plan(widget.siteId).then((p) => mounted && p != null ? setState(() => _plan = p) : null, onError: (_) {});
  }

  Future<void> _start() => run(() async {
        final e = await widget.onStart(_avoid);
        if (mounted) Navigator.pop(context, e);
      });

  @override
  Widget build(BuildContext context) => SheetBody(
        title: widget.drill ? tr('Lancer un exercice ?') : tr('Faire évacuer le site ?'),
        hint: widget.drill
            ? tr('{0} : tout le monde reçoit une alerte marquée « Exercice » et doit répondre à l’appel.', [widget.siteName])
            : tr('{0} : tout le monde reçoit une alerte et doit répondre à l’appel.', [widget.siteName]),
        children: [
          if ((_plan?.exits.length ?? 0) > 1) ...[ExitPicker(boards: widget.boards, plan: _plan!, avoid: _avoid, onChanged: (l) => setState(() => _avoid = l)), const SizedBox(height: 16)],
          FormError(error),
          GradientButton(
            key: const Key('start-evacuation'),
            label: widget.drill ? tr('Lancer') : tr('Faire évacuer'),
            icon: Icons.campaign_rounded,
            gradient: widget.drill ? SafeLensGradients.brand : stopGradient,
            glow: widget.drill ? SafeLensColors.orange : emergencyRed,
            busy: busy,
            onPressed: _start,
          ),
          const SizedBox(height: 6),
          TextButton(onPressed: busy ? null : () => Navigator.pop(context), child: Text(tr('Annuler'))),
        ],
      );
}

/// Pendant l'alerte : ouvrir ou barrer des issues. Tout le monde est prévenu.
class ExitsSheet extends StatefulWidget {
  const ExitsSheet({super.key, required this.boards, required this.plan, required this.emergency, required this.onSend});

  final SiteBoardRepository boards;
  final SitePlan plan;
  final Emergency emergency;
  final Future<Emergency> Function(List<Offset> avoid) onSend;

  @override
  State<ExitsSheet> createState() => _ExitsSheetState();
}

class _ExitsSheetState extends State<ExitsSheet> with FormRunner {
  late List<Offset> _avoid = [for (final m in widget.plan.exits) if (widget.emergency.avoids(m)) m.at];

  @override
  Widget build(BuildContext context) => SheetBody(title: tr('Issues à éviter'), hint: tr('Tout le site le reçoit.'), children: [
        ExitPicker(boards: widget.boards, plan: widget.plan, avoid: _avoid, onChanged: (l) => setState(() => _avoid = l)),
        FormError(error),
        const SizedBox(height: 16),
        GradientButton(
          key: const Key('send-exits'),
          label: tr('Envoyer'),
          busy: busy,
          onPressed: () => run(() async {
            final e = await widget.onSend(_avoid);
            if (context.mounted) Navigator.pop(context, e);
          }),
        ),
      ]);
}
