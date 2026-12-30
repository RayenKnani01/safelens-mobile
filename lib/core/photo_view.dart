import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import 'i18n.dart';
import 'icons.dart';
import 'motion.dart';

/// Photo en grand : pincer ou toucher deux fois pour zoomer, tirer vers le bas ou « Fermer » pour revenir.
/// Une preuve ou une fuite se juge sur les détails.
Future<void> openPhoto(BuildContext context, String url, Map<String, String> headers) => Navigator.push(
      context,
      PageRouteBuilder<void>(
        opaque: false,
        transitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (_, __, ___) => PhotoView(url: url, headers: headers),
        transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
      ),
    );

class PhotoView extends StatefulWidget {
  const PhotoView({super.key, required this.url, required this.headers});

  final String url;
  final Map<String, String> headers;

  @override
  State<PhotoView> createState() => _PhotoViewState();
}

class _PhotoViewState extends State<PhotoView> with TickerProviderStateMixin {
  final _zoom = TransformationController();
  Offset _at = Offset.zero;

  /// Distance tirée vers le bas : le doigt la règle, puis un ressort prend la suite à la même vitesse.
  late final _pull = AnimationController.unbounded(vsync: this, value: 0);
  late final _zooming = AnimationController(vsync: this, duration: const Duration(milliseconds: 320));
  Matrix4Tween? _path;
  double _finger = 0;

  bool get _zoomed => _zoom.value.getMaxScaleOnAxis() > 1.01;

  @override
  void initState() {
    super.initState();
    _zooming.addListener(() => _zoom.value = _path!.transform(const SpringCurve().transform(_zooming.value)));
  }

  @override
  void dispose() {
    _zooming.dispose();
    _pull.dispose();
    _zoom.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    const k = 2.5;
    final to = _zoomed ? Matrix4.identity() : (Matrix4.identity()..translateByDouble(-_at.dx * (k - 1), -_at.dy * (k - 1), 0, 1)..scaleByDouble(k, k, 1, 1));
    if (Motion.reduced(context)) {
      _zoom.value = to;
    } else {
      _path = Matrix4Tween(begin: _zoom.value.clone(), end: to);
      await _zooming.forward(from: 0);
    }
    if (mounted) setState(() {});
  }

  void _grab(DragStartDetails d) {
    _pull.stop(); // rattrapée pendant son retour
    _finger = _pull.value;
  }

  void _move(DragUpdateDetails d) {
    _finger += d.delta.dy;
    // Vers le haut, rien à fermer : la photo résiste.
    _pull.value = _finger >= 0 ? _finger : -Springs.rubber(-_finger, 300, 0.3);
  }

  void _release(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0, height = MediaQuery.sizeOf(context).height;
    // Là où elle s'arrêterait d'elle-même, pas là où le doigt l'a lâchée.
    if (_pull.value + Springs.project(v) > 150) {
      Navigator.pop(context);
      if (!Motion.reduced(context)) _pull.animateWith(SpringSimulation(Springs.of(response: 0.4), _pull.value, height, v));
    } else if (Motion.reduced(context)) {
      _pull.value = 0;
    } else {
      _pull.animateWith(SpringSimulation(Springs.of(damping: 0.85, response: 0.32), _pull.value, 0, v));
    }
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: AnimatedBuilder(
          animation: _pull,
          builder: (context, child) => Scaffold(backgroundColor: Colors.black.withValues(alpha: (1 - _pull.value.abs() / 500).clamp(0.3, 1)), body: child),
          child: Stack(children: [
            Positioned.fill(
              child: GestureDetector(
                onDoubleTapDown: (d) => _at = d.localPosition,
                onDoubleTap: _toggle,
                // Tirer pour fermer, seulement quand la photo n'est pas agrandie : sinon le geste la déplace.
                onVerticalDragStart: _zoomed ? null : _grab,
                onVerticalDragUpdate: _zoomed ? null : _move,
                onVerticalDragEnd: _zoomed ? null : _release,
                child: AnimatedBuilder(
                  animation: _pull,
                  builder: (_, child) => Transform.translate(
                    offset: Offset(0, _pull.value),
                    child: Transform.scale(scale: 1 - (_pull.value / 2400).clamp(0.0, 0.2), child: child),
                  ),
                  child: InteractiveViewer(
                    transformationController: _zoom,
                    maxScale: 5,
                    panEnabled: _zoomed,
                    onInteractionEnd: (_) => setState(() {}),
                    child: SizedBox.expand(
                      child: Image.network(widget.url,
                          headers: widget.headers,
                          fit: BoxFit.contain,
                          semanticLabel: tr('Photo'),
                          loadingBuilder: (_, child, p) => p == null ? child : const Center(child: CupertinoActivityIndicator(color: Colors.white, radius: 14)),
                          errorBuilder: (_, __, ___) => const Center(child: AppIcon(Icons.image_not_supported_outlined, color: Colors.white70, size: 44))),
                    ),
                  ),
                ),
              ),
            ),
            PositionedDirectional(
              top: MediaQuery.paddingOf(context).top + 6,
              end: 12,
              child: IconButton(
                key: const Key('close-photo'),
                tooltip: tr('Fermer'),
                style: IconButton.styleFrom(backgroundColor: Colors.white24, minimumSize: const Size.square(44)),
                onPressed: () => Navigator.pop(context),
                icon: const AppIcon(Icons.close_rounded, color: Colors.white, size: 22),
              ),
            ),
          ]),
        ),
      );
}
