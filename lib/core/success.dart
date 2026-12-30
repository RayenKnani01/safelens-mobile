import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'icons.dart';

import 'motion.dart';
import 'theme.dart';

/// Confirmation plein écran : coche dessinée, anneau et éclats. Se ferme seule, ou au toucher.
/// [offline] : rapport gardé sur le téléphone (bleu, icône nuage) au lieu d'envoyé (vert).
Future<void> showSuccess(BuildContext context, {required String title, String? subtitle, bool offline = false}) {
  HapticFeedback.mediumImpact();
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: title,
    barrierColor: SafeLensColors.night.withValues(alpha: 0.6),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, __, ___) => SuccessCard(title: title, subtitle: subtitle, offline: offline),
    transitionBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
  );
}

class SuccessCard extends StatefulWidget {
  const SuccessCard({super.key, required this.title, this.subtitle, this.offline = false});

  final String title;
  final String? subtitle;
  final bool offline;

  @override
  State<SuccessCard> createState() => _SuccessCardState();
}

class _SuccessCardState extends State<SuccessCard> with SingleTickerProviderStateMixin {
  // L'animation sert aussi de minuterie : à la fin, la carte se ferme.
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2100));
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _c
      ..addStatusListener((s) => s == AnimationStatus.completed ? _close() : null)
      ..forward();
  }

  void _close() {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.pop(context);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.offline ? SafeLensColors.sky : SafeLensColors.teal;
    final reduced = Motion.reduced(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _close,
      child: Center(
        child: Semantics(
          liveRegion: true,
          container: true,
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, __) {
              final t = reduced ? 1.0 : _c.value;
              final pop = Curves.easeOutCubic.transform((t / 0.18).clamp(0.0, 1.0));
              return Transform.scale(
                scale: 0.8 + 0.2 * pop,
                child: Material(
                  key: const Key('success'),
                  color: SafeLensColors.card,
                  borderRadius: BorderRadius.circular(isIos ? 24 : 32),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 300, minWidth: 260),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        SizedBox(
                          width: 150,
                          height: 130,
                          child: CustomPaint(
                            painter: _BurstPainter(t, color, check: !widget.offline),
                            child: widget.offline
                                ? Center(child: AppIcon(Icons.cloud_upload_rounded, color: Colors.white, size: 40 * pop))
                                : null,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(widget.title,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: SafeLensColors.ink, height: 1.25)),
                        if (widget.subtitle != null) ...[
                          const SizedBox(height: 6),
                          Text(widget.subtitle!,
                              textAlign: TextAlign.center, style: TextStyle(color: SafeLensColors.muted, fontSize: 14, height: 1.4)),
                        ],
                      ]),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _BurstPainter extends CustomPainter {
  _BurstPainter(this.t, this.color, {required this.check});

  final double t;
  final Color color;
  final bool check;

  static const _palette = [SafeLensColors.orange, Color(0xFFFFA36B), SafeLensColors.brandPetrol, SafeLensColors.amber, SafeLensColors.teal];

  static double _part(double t, double a, double b, [Curve curve = Curves.easeOutCubic]) =>
      curve.transform(((t - a) / (b - a)).clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    const r = 40.0;

    // Anneau qui s'éloigne.
    final ring = _part(t, 0.12, 0.45);
    if (ring > 0 && ring < 1) {
      canvas.drawCircle(
          c, r + 26 * ring, Paint()..style = PaintingStyle.stroke..strokeWidth = 5 * (1 - ring) + 0.5..color = color.withValues(alpha: 0.6 * (1 - ring)));
    }
    // Éclats.
    final burst = _part(t, 0.16, 0.6);
    if (burst > 0 && burst < 1) {
      for (var i = 0; i < 14; i++) {
        final a = i / 14 * 2 * math.pi + (i.isEven ? 0.12 : -0.08);
        final d = r + 6 + (i.isEven ? 30 : 20) * burst;
        canvas.drawCircle(c + Offset(math.cos(a), math.sin(a)) * d, (i.isEven ? 4 : 3) * (1 - burst),
            Paint()..color = _palette[i % _palette.length]);
      }
    }
    // Disque.
    final disc = _part(t, 0, 0.2, Curves.easeOutCubic);
    canvas.drawCircle(c, r * disc, Paint()..color = SafeLensColors.readable(color, on: Colors.white));
    if (!check) return;
    // Coche tracée au stylo.
    final draw = _part(t, 0.18, 0.4);
    if (draw <= 0) return;
    final path = Path()
      ..moveTo(c.dx - 17, c.dy + 1)
      ..lineTo(c.dx - 5, c.dy + 13)
      ..lineTo(c.dx + 18, c.dy - 12);
    final m = path.computeMetrics().first;
    canvas.drawPath(
        m.extractPath(0, m.length * draw),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = Colors.white);
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.t != t;
}
