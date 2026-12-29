import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'i18n.dart';
import 'icons.dart';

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

class _PhotoViewState extends State<PhotoView> {
  final _zoom = TransformationController();
  Offset _at = Offset.zero;
  double _pull = 0;

  bool get _zoomed => _zoom.value.getMaxScaleOnAxis() > 1.01;

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  void _toggle() => setState(() {
        const k = 2.5;
        _zoom.value = _zoomed ? Matrix4.identity() : (Matrix4.identity()..translateByDouble(-_at.dx * (k - 1), -_at.dy * (k - 1), 0, 1)..scaleByDouble(k, k, 1, 1));
      });

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: Colors.black.withValues(alpha: (1 - _pull / 400).clamp(0.4, 1)),
          body: Stack(children: [
            Positioned.fill(
              child: GestureDetector(
                onDoubleTapDown: (d) => _at = d.localPosition,
                onDoubleTap: _toggle,
                // Tirer pour fermer, seulement quand la photo n'est pas agrandie : sinon le geste la déplace.
                onVerticalDragUpdate: _zoomed ? null : (d) => setState(() => _pull = (_pull + d.delta.dy).clamp(0, 400)),
                onVerticalDragEnd: _zoomed ? null : (d) => _pull > 110 || (d.primaryVelocity ?? 0) > 900 ? Navigator.pop(context) : setState(() => _pull = 0),
                child: Transform.translate(
                  offset: Offset(0, _pull),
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
