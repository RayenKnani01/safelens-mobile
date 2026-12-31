import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/adaptive.dart';
import '../../core/api_client.dart';
import '../../core/i18n.dart';
import '../../core/icons.dart';
import '../../core/motion.dart';
import '../../core/ui.dart';
import '../../core/theme.dart';
import 'site_board.dart';

/// Rectangle occupé par le plan, entier et sans déformation.
Rect planRect(Size plan, Size box) => Alignment.center.inscribe(applyBoxFit(BoxFit.contain, plan, box).destination, Offset.zero & box);

/// Zones et secours par-dessus le plan. Leur taille ne change pas quand on zoome : ils s'écartent et restent lisibles.
class PlanOverlay extends StatelessWidget {
  const PlanOverlay({super.key, required this.plan, required this.rect, this.zoom, this.only, this.avoids});

  final SitePlan plan;
  final Rect rect;
  final Matrix4? zoom;

  /// Un seul type de repère en avant, les autres s'effacent.
  final MarkerKind? only;

  /// Issues à ne pas prendre pendant une alerte.
  final bool Function(PlanMarker m)? avoids;

  @override
  Widget build(BuildContext context) {
    final near = (zoom?.getMaxScaleOnAxis() ?? 1) > 1.5;
    /// [text] : un nom reste entier au bord de l'écran ; un signe, lui, ne quitte jamais sa place.
    Widget at(Offset o, Widget child, {required bool faded, bool text = false, double below = 0}) {
      var p = rect.topLeft + Offset(o.dx * rect.width, o.dy * rect.height);
      if (zoom != null) p = MatrixUtils.transformPoint(zoom!, p);
      return Positioned.fill(child: CustomSingleChildLayout(delegate: _Spot(p, keepIn: text, below: below), child: Opacity(opacity: faded ? 0.25 : 1, child: child)));
    }

    Widget name(String t, Color back, Color ink) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(color: back, borderRadius: BorderRadius.circular(999), boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 3, offset: Offset(0, 1))]),
          child: Text(t, style: TextStyle(color: ink, fontSize: near ? 12.5 : 10, height: 1.3, fontWeight: FontWeight.w700)),
        );
    return IgnorePointer(
      child: MediaQuery.withNoTextScaling(
        child: Stack(clipBehavior: Clip.hardEdge, children: [
          for (final z in plan.zones) at(z.at, name(z.name, const Color(0xE60B3C49), Colors.white), faded: only != null, text: true),
          for (final m in plan.markers) ...[
            at(m.at, PlanSign(m.kind, size: near || only == m.kind ? 30 : 21, barred: avoids?.call(m) ?? false), faded: only != null && only != m.kind),
            if (m.label.isNotEmpty && (near || only == m.kind || m.kind == MarkerKind.assembly))
              at(m.at, name(m.label, const Color(0xF2FFFFFF), const Color(0xFF0A2E38)), faded: only != null && only != m.kind, text: true, below: (near || only == m.kind ? 30 : 21) / 2 + 2),
          ],
        ]),
      ),
    );
  }
}

/// Centre l'enfant sur [at], ou le pose [below] pixels dessous.
class _Spot extends SingleChildLayoutDelegate {
  const _Spot(this.at, {required this.keepIn, required this.below});

  final Offset at;
  final bool keepIn;
  final double below;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints box) => box.loosen();

  @override
  Offset getPositionForChild(Size box, Size child) {
    final x = at.dx - child.width / 2, y = below > 0 ? at.dy + below : at.dy - child.height / 2;
    // Un point sorti de l'écran emporte son nom avec lui.
    final seen = at.dx >= 0 && at.dx <= box.width;
    return Offset(keepIn && seen && child.width < box.width - 4 ? x.clamp(2, box.width - child.width - 2) : x, y);
  }

  @override
  bool shouldRelayout(_Spot old) => old.at != at || old.keepIn != keepIn || old.below != below;
}

class PlanSign extends StatelessWidget {
  const PlanSign(this.kind, {super.key, this.size = 26, this.barred = false});

  final MarkerKind kind;
  final double size;

  /// Issue à ne pas prendre : rouge et barrée.
  final bool barred;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: barred ? const Color(0xFFC1121F) : kind.color,
          borderRadius: BorderRadius.circular(size * 0.24),
          border: Border.all(color: Colors.white, width: size > 24 ? 2 : 1.5),
          boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 4, offset: Offset(0, 1))],
        ),
        // Les panneaux de sécurité sont les mêmes partout : pas d'icône propre à l'iPhone ici.
        child: Icon(barred ? Icons.close_rounded : kind.icon, color: Colors.white, size: size * (barred ? 0.78 : 0.66)),
      );
}

/// Aperçu du plan dans une page : toucher pour l'ouvrir en grand.
class PlanPreview extends StatefulWidget {
  const PlanPreview({super.key, required this.repository, required this.plan, required this.onTap});

  final SiteBoardRepository repository;
  final SitePlan plan;
  final VoidCallback onTap;

  @override
  State<PlanPreview> createState() => _PlanPreviewState();
}

class _PlanPreviewState extends State<PlanPreview> {
  late Future<Uint8List> _image = widget.repository.image(widget.plan);

  @override
  void didUpdateWidget(PlanPreview old) {
    super.didUpdateWidget(old);
    if (old.plan.url != widget.plan.url) _image = widget.repository.image(widget.plan);
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: tr('Plan du site'),
        excludeSemantics: true,
        onTap: widget.onTap,
        child: Pressable(
          onTap: widget.onTap,
          scale: 0.98,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: ColoredBox(
              color: Colors.white,
              child: AspectRatio(
                aspectRatio: (widget.plan.size.width / widget.plan.size.height).clamp(0.9, 2.4),
                child: FutureBuilder(
                  future: _image,
                  builder: (context, s) => s.hasError
                      ? const Center(child: AppIcon(Icons.wifi_off_rounded, color: Color(0xFF51686F), size: 28))
                      : !s.hasData
                          ? const Center(child: Spinner(color: Color(0xFF51686F)))
                          : LayoutBuilder(builder: (context, box) => Stack(children: [
                                Positioned.fill(child: Image.memory(s.data!, fit: BoxFit.contain, cacheWidth: 1200, gaplessPlayback: true)),
                                Positioned.fill(child: PlanOverlay(plan: widget.plan, rect: planRect(widget.plan.size, box.biggest))),
                              ])),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Plan en grand : pincer ou toucher deux fois pour zoomer, toucher un signe en bas pour ne voir que lui.
class PlanScreen extends StatefulWidget {
  const PlanScreen({super.key, required this.repository, required this.siteId, this.plan, this.only, this.avoids});

  final SiteBoardRepository repository;
  final String siteId;
  final SitePlan? plan;

  /// En urgence, le point de rassemblement est mis en avant d'emblée.
  final MarkerKind? only;
  final bool Function(PlanMarker m)? avoids;

  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> with SingleTickerProviderStateMixin {
  final _zoom = TransformationController();
  late final _zooming = AnimationController(vsync: this, duration: const Duration(milliseconds: 320));
  Matrix4Tween? _path;
  Offset _at = Offset.zero;
  late SitePlan? _plan = widget.plan;
  Uint8List? _image;
  String? _error;
  late MarkerKind? _only = widget.only;

  @override
  void initState() {
    super.initState();
    _zooming.addListener(() => _zoom.value = _path!.transform(const SpringCurve().transform(_zooming.value)));
    _load();
  }

  @override
  void dispose() {
    _zooming.dispose();
    _zoom.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final p = _plan ?? await widget.repository.plan(widget.siteId);
      if (p == null) throw ApiException(tr('Ce site n’a pas encore de plan.'));
      final data = await widget.repository.image(p);
      if (mounted) {
        setState(() {
          _plan = p;
          _image = data;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  void _toggle() {
    const k = 2.6;
    final zoomed = _zoom.value.getMaxScaleOnAxis() > 1.01;
    final to = zoomed ? Matrix4.identity() : (Matrix4.identity()..translateByDouble(-_at.dx * (k - 1), -_at.dy * (k - 1), 0, 1)..scaleByDouble(k, k, 1, 1));
    if (Motion.reduced(context)) {
      _zoom.value = to;
    } else {
      _path = Matrix4Tween(begin: _zoom.value.clone(), end: to);
      _zooming.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _plan, image = _image;
    final kinds = [for (final k in MarkerKind.values) if (p?.markers.any((m) => m.kind == k) ?? false) k];
    return Scaffold(
      appBar: TopBar(title: p?.siteName ?? tr('Plan du site')),
      body: _error != null
          ? EmptyState(icon: Icons.map_outlined, text: _error!, photo: Photos.platform, action: tr('Réessayer'), onAction: _load)
          : p == null || image == null
              ? const Center(child: CircularProgressIndicator.adaptive())
              : Column(children: [
                  Expanded(
                    // Un plan est dessiné sur blanc : le fond aussi, même en mode sombre.
                    child: ColoredBox(
                      color: Colors.white,
                      child: LayoutBuilder(builder: (context, box) {
                        final rect = planRect(p.size, box.biggest);
                        return Stack(children: [
                          GestureDetector(
                            onDoubleTapDown: (d) => _at = d.localPosition,
                            onDoubleTap: _toggle,
                            child: InteractiveViewer(
                              transformationController: _zoom,
                              maxScale: 8,
                              onInteractionStart: (_) => _zooming.stop(), // le doigt reprend la main pendant le zoom
                              child: SizedBox.expand(child: Image.memory(image, key: const Key('plan-image'), fit: BoxFit.contain, filterQuality: FilterQuality.medium, semanticLabel: tr('Plan du site'))),
                            ),
                          ),
                          Positioned.fill(child: AnimatedBuilder(animation: _zoom, builder: (_, __) => PlanOverlay(plan: p, rect: rect, zoom: _zoom.value, only: _only, avoids: widget.avoids))),
                        ]);
                      }),
                    ),
                  ),
                  if (kinds.isNotEmpty)
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                        child: SizedBox(
                          width: double.infinity,
                          child: Wrap(spacing: 8, runSpacing: 2, children: [
                            for (final k in kinds)
                              ChoiceChip(
                                key: Key('sign-${k.name}'),
                                avatar: PlanSign(k, size: 22),
                                label: Text('${k.label}${p.markers.where((m) => m.kind == k).length > 1 ? ' (${p.markers.where((m) => m.kind == k).length})' : ''}'),
                                selected: _only == k,
                                showCheckmark: false,
                                onSelected: (on) {
                                  HapticFeedback.selectionClick();
                                  setState(() => _only = on ? k : null);
                                },
                              ),
                          ]),
                        ),
                      ),
                    ),
                ]),
    );
  }
}

/// Plan d'évacuation : seulement les issues, en grand, et le rassemblement. [focus] : l'issue sur laquelle zoomer.
class EscapeMap extends StatefulWidget {
  const EscapeMap({super.key, required this.repository, required this.plan, required this.avoids, this.focus});

  final SiteBoardRepository repository;
  final SitePlan plan;
  final bool Function(PlanMarker m) avoids;
  final PlanMarker? focus;

  @override
  State<EscapeMap> createState() => _EscapeMapState();
}

class _EscapeMapState extends State<EscapeMap> with TickerProviderStateMixin {
  final _zoom = TransformationController();
  late final AnimationController _zooming = AnimationController(vsync: this, duration: const Duration(milliseconds: 380))..addListener(() => _zoom.value = _path!.transform(const SpringCurve().transform(_zooming.value)));
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  late final Future<Uint8List> _image = widget.repository.image(widget.plan);
  Matrix4Tween? _path;
  Rect _rect = Rect.zero;
  Size _box = Size.zero;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Motion.loops(context) ? _pulse.repeat() : _pulse.stop();
  }

  @override
  void didUpdateWidget(EscapeMap old) {
    super.didUpdateWidget(old);
    if (old.focus != widget.focus) _go(widget.focus);
  }

  @override
  void dispose() {
    _pulse.dispose();
    _zooming.dispose();
    _zoom.dispose();
    super.dispose();
  }

  /// Amène une issue au milieu, sans jamais montrer le vide autour du plan.
  void _go(PlanMarker? m) {
    var to = Matrix4.identity();
    if (m != null) {
      const k = 2.4;
      final p = _rect.topLeft + Offset(m.at.dx * _rect.width, m.at.dy * _rect.height);
      to = Matrix4.identity()
        ..translateByDouble((_box.width / 2 - p.dx * k).clamp(_box.width * (1 - k), 0), (_box.height / 2 - p.dy * k).clamp(_box.height * (1 - k), 0), 0, 1)
        ..scaleByDouble(k, k, 1, 1);
    }
    if (Motion.reduced(context)) {
      _zoom.value = to;
    } else {
      _path = Matrix4Tween(begin: _zoom.value.clone(), end: to);
      _zooming.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Colors.white,
        child: FutureBuilder(
          future: _image,
          builder: (context, s) => s.hasError
              ? const Center(child: AppIcon(Icons.wifi_off_rounded, color: Color(0xFF51686F), size: 28))
              : !s.hasData
                  ? const Center(child: Spinner(color: Color(0xFF51686F)))
                  : LayoutBuilder(builder: (context, box) {
                      _box = box.biggest;
                      _rect = planRect(widget.plan.size, _box);
                      return Stack(clipBehavior: Clip.hardEdge, children: [
                        InteractiveViewer(
                          transformationController: _zoom,
                          maxScale: 8,
                          onInteractionStart: (_) => _zooming.stop(),
                          child: SizedBox.expand(child: Image.memory(s.data!, fit: BoxFit.contain, cacheWidth: 2000, filterQuality: FilterQuality.medium, semanticLabel: tr('Plan du site'))),
                        ),
                        Positioned.fill(child: IgnorePointer(child: MediaQuery.withNoTextScaling(child: AnimatedBuilder(animation: _zoom, builder: (_, __) => Stack(clipBehavior: Clip.hardEdge, children: _signs()))))),
                      ]);
                    }),
        ),
      );

  List<Widget> _signs() {
    final near = _zoom.value.getMaxScaleOnAxis() > 1.5;
    final meeting = widget.plan.markers.where((m) => m.kind == MarkerKind.assembly).toList();
    final exits = widget.plan.exits;
    Widget at(PlanMarker m, Widget child, {double below = 0}) {
      final p = MatrixUtils.transformPoint(_zoom.value, _rect.topLeft + Offset(m.at.dx * _rect.width, m.at.dy * _rect.height));
      return Positioned.fill(child: CustomSingleChildLayout(delegate: _Spot(p, keepIn: below > 0, below: below), child: child));
    }

    Widget name(String t, Color back, {bool barred = false}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: back, borderRadius: BorderRadius.circular(999), border: Border.all(color: Colors.white), boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 3, offset: Offset(0, 1))]),
          child: Text(t, style: TextStyle(color: Colors.white, fontSize: 12.5, height: 1.3, fontWeight: FontWeight.w700, decoration: barred ? TextDecoration.lineThrough : null, decorationColor: Colors.white, decorationThickness: 2)),
        );
    return [
      for (final m in meeting) ...[
        at(m, PlanSign(m.kind, size: near ? 32 : 26)),
        if (m.label.isNotEmpty && (near || meeting.length == 1)) at(m, name(m.label, SafeLensColors.brandPetrol), below: 19),
      ],
      // Les issues à éviter dessous, les bonnes par-dessus : ce sont elles qu'on cherche.
      for (final m in exits.where(widget.avoids)) ...[at(m, PlanSign(m.kind, size: 32, barred: true)), if (m.label.isNotEmpty) at(m, name(m.label, const Color(0xFFC1121F), barred: true), below: 19)],
      for (final m in exits.where((m) => !widget.avoids(m))) ...[
        at(
          m,
          SizedBox.square(
            dimension: 84,
            child: Stack(alignment: Alignment.center, children: [
              FadeTransition(
                opacity: Tween(begin: 0.55, end: 0.0).animate(_pulse),
                child: ScaleTransition(scale: Tween(begin: 0.45, end: 1.0).animate(CurvedAnimation(parent: _pulse, curve: Curves.easeOut)), child: const DecoratedBox(decoration: BoxDecoration(color: Color(0xFF00843D), shape: BoxShape.circle), child: SizedBox.expand())),
              ),
              PlanSign(m.kind, size: 42),
            ]),
          ),
        ),
        if (m.label.isNotEmpty) at(m, name(m.label, const Color(0xFF00843D)), below: 24),
      ],
    ];
  }
}
