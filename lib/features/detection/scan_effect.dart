import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/motion.dart';
import '../../core/theme.dart';
import 'detection_view.dart';
import 'on_device_detector.dart';
import 'yolo_postprocess.dart';

/// Aperçu pendant l'analyse : un trait de lumière balaie la photo, et les éléments repérés par le téléphone
/// s'encadrent à son passage. Sans photo, une onde représente la note vocale.
class AiScanPreview extends StatefulWidget {
  const AiScanPreview({super.key, this.photo, this.result, this.height = 170});

  final String? photo;
  final DeviceResult? result;
  final double height;

  @override
  State<AiScanPreview> createState() => _AiScanPreviewState();
}

class _AiScanPreviewState extends State<AiScanPreview> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1900));
  double _seen = 0; // plus bas atteint par le trait : les cadres déjà révélés restent visibles

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      if (_c.value > _seen) _seen = _c.value;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.loops(context)) {
      if (!_c.isAnimating) _c.repeat(reverse: true);
    } else {
      _c.stop();
      _c.value = 1;
    }
  }

  @override
  void didUpdateWidget(AiScanPreview old) {
    super.didUpdateWidget(old);
    if (old.photo != widget.photo) _seen = 0;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final photo = widget.photo;
    final r = widget.result;
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        key: const Key('ai-scan'),
        height: photo == null ? 76 : widget.height,
        width: double.infinity,
        child: RepaintBoundary(
          child: Stack(fit: StackFit.expand, children: [
            if (photo == null)
              const DecoratedBox(decoration: BoxDecoration(gradient: SafeLensGradients.ai))
            else
              Image.file(File(photo), fit: BoxFit.cover, cacheWidth: 900,
                  errorBuilder: (_, __, ___) => const DecoratedBox(decoration: BoxDecoration(gradient: SafeLensGradients.ai))),
            if (photo != null) ColoredBox(color: SafeLensColors.ink.withValues(alpha: 0.18)),
            AnimatedBuilder(
              animation: _c,
              builder: (_, __) => CustomPaint(
                painter: photo == null
                    ? _WavePainter(_c.value)
                    : _ScanPainter(
                        t: Curves.easeInOut.transform(_c.value),
                        seen: Curves.easeInOut.transform(_seen),
                        detections: r?.detections ?? const [],
                        image: r == null ? null : Size(r.width.toDouble(), r.height.toDouble()),
                      ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _ScanPainter extends CustomPainter {
  _ScanPainter({required this.t, required this.seen, required this.detections, required this.image});

  final double t;
  final double seen;
  final List<Detection> detections;
  final Size? image;

  @override
  void paint(Canvas canvas, Size size) {
    final y = t * size.height;
    // Traînée puis trait lumineux.
    final trail = Rect.fromLTWH(0, y - 46, size.width, 92);
    canvas.drawRect(
        trail,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x008F55FF), Color(0x668F55FF), Color(0x008F55FF)],
          ).createShader(trail));
    canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        Paint()
          ..strokeWidth = 2.5
          ..color = Colors.white);

    // Coins de visée.
    final corner = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3
      ..color = Colors.white.withValues(alpha: 0.95);
    const m = 12.0, l = 20.0;
    for (final (x, dx) in [(m, 1.0), (size.width - m, -1.0)]) {
      for (final (cy, dy) in [(m, 1.0), (size.height - m, -1.0)]) {
        canvas.drawPath(
            Path()
              ..moveTo(x + dx * l, cy)
              ..lineTo(x, cy)
              ..lineTo(x, cy + dy * l),
            corner);
      }
    }

    // Cadres : même recadrage que BoxFit.cover.
    final im = image;
    if (im == null || im.isEmpty) return;
    final scale = math.max(size.width / im.width, size.height / im.height);
    final shown = Size(im.width * scale, im.height * scale);
    final origin = Offset((size.width - shown.width) / 2, (size.height - shown.height) / 2);
    for (final d in detections) {
      final box = Rect.fromLTWH(origin.dx + d.left * shown.width, origin.dy + d.top * shown.height, d.width * shown.width, d.height * shown.height)
          .intersect(Offset.zero & size);
      if (box.width <= 4 || box.height <= 4) continue;
      final shownAt = ((seen * size.height - box.top) / 40).clamp(0.0, 1.0);
      if (shownAt == 0) continue;
      final c = detectionColor(d.label);
      canvas.drawRRect(
          RRect.fromRectAndRadius(box.inflate(10 * (1 - shownAt)), const Radius.circular(8)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..color = c.withValues(alpha: shownAt));
    }
  }

  @override
  bool shouldRepaint(_ScanPainter old) => old.t != t || old.detections != detections || old.image != image;
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    const n = 31;
    final step = size.width / (n + 1);
    final p = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = step * 0.42
      ..color = Colors.white.withValues(alpha: 0.92);
    for (var i = 0; i < n; i++) {
      final k = math.sin(i * 0.55 + t * 5).abs() * (0.35 + 0.65 * math.sin((i + 1) / (n + 1) * math.pi));
      final h = 6 + k * size.height * 0.55;
      final x = step * (i + 1);
      canvas.drawLine(Offset(x, (size.height - h) / 2), Offset(x, (size.height + h) / 2), p);
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.t != t;
}

/// Champ rempli par l'IA : il se dévoile à son tour ([order]) avec un reflet, puis garde un halo violet.
/// Le texte est déjà dans le champ : seul l'affichage est échelonné.
class AiReveal extends StatefulWidget {
  const AiReveal({super.key, required this.on, required this.value, required this.child, this.order = 0, this.radius = 16});

  final bool on;
  final Object? value;
  final int order;
  final double radius;
  final Widget child;

  @override
  State<AiReveal> createState() => _AiRevealState();
}

class _AiRevealState extends State<AiReveal> with SingleTickerProviderStateMixin {
  static const _step = 170, _length = 650;
  late final _total = widget.order * _step + _length;
  late final _c = AnimationController(vsync: this, duration: Duration(milliseconds: _total), value: 1);

  @override
  void didUpdateWidget(AiReveal old) {
    super.didUpdateWidget(old);
    if (widget.on && (!old.on || old.value != widget.value) && !Motion.reduced(context)) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        child: widget.child,
        builder: (_, child) {
          final start = widget.order * _step / _total;
          final t = ((_c.value - start) / (1 - start)).clamp(0.0, 1.0);
          final e = Curves.easeOutCubic.transform(t);
          return DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.radius),
              boxShadow: widget.on
                  ? [BoxShadow(color: SafeLensColors.violet.withValues(alpha: 0.22 * e + 0.3 * math.sin(t * math.pi)), blurRadius: 18, spreadRadius: -2)]
                  : const [],
            ),
            child: Opacity(
              opacity: 0.25 + 0.75 * e,
              child: Transform.translate(
                offset: Offset(0, 8 * (1 - e)),
                child: Stack(children: [
                  child!,
                  if (t > 0 && t < 1)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(widget.radius),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment(-3 + 4 * t, -0.3),
                                end: Alignment(-1 + 4 * t, 0.3),
                                colors: const [Color(0x008F55FF), Color(0x448F55FF), Color(0x008F55FF)],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          );
        },
      );
}
