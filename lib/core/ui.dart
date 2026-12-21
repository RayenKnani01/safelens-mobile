import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'theme.dart';

/// Réduit légèrement l'élément pendant l'appui : retour tactile fluide.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap, this.scale = 0.96});

  final Widget child;
  final VoidCallback? onTap;
  final double scale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (widget.onTap != null && v != _down) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? widget.scale : 1,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: widget.child,
        ),
      );
}

/// Bouton principal en dégradé, avec halo coloré.
class GradientButton extends StatelessWidget {
  const GradientButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.busy = false,
    this.gradient = SafeLensGradients.brand,
    this.glow = SafeLensColors.orange,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool busy;
  final Gradient gradient;
  final Color glow;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: Pressable(
        onTap: enabled ? onPressed : null,
        child: AnimatedOpacity(
          opacity: onPressed == null && !busy ? 0.5 : 1,
          duration: const Duration(milliseconds: 200),
          child: Container(
            height: 56,
            decoration: BoxDecoration(
              gradient: gradient,
              borderRadius: BorderRadius.circular(18),
              boxShadow: enabled ? SafeLensShadows.glow(glow) : null,
            ),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: busy
                  ? Row(key: ValueKey(label), mainAxisSize: MainAxisSize.min, children: [
                      const SizedBox(
                          width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)),
                      const SizedBox(width: 12),
                      Flexible(child: _label(label)),
                    ])
                  : Row(key: const ValueKey('idle'), mainAxisSize: MainAxisSize.min, children: [
                      if (icon != null) ...[Icon(icon, color: Colors.white, size: 20), const SizedBox(width: 10)],
                      Flexible(child: _label(label)),
                    ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _label(String t) => Text(t,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700));
}

/// Carte blanche arrondie avec ombre douce.
class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap, this.radius = 22});

  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: SafeLensColors.card,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: SafeLensShadows.card,
      ),
      child: child,
    );
    return onTap == null ? box : Pressable(onTap: onTap, scale: 0.98, child: box);
  }
}

/// Icône dans une pastille au fond doux.
class SoftIcon extends StatelessWidget {
  const SoftIcon(this.icon, {super.key, required this.color, required this.background, this.size = 18, this.padding = 8});

  final IconData icon;
  final Color color;
  final Color background;
  final double size;
  final double padding;

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.all(padding),
        decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(size * 0.7)),
        child: Icon(icon, color: color, size: size),
      );
}

/// En-tête en dégradé avec bulles qui flottent lentement.
class GradientHeader extends StatefulWidget {
  const GradientHeader({super.key, required this.child, this.radius = 36, this.gradient = SafeLensGradients.hero});

  final Widget child;
  final double radius;
  final Gradient gradient;

  @override
  State<GradientHeader> createState() => _GradientHeaderState();
}

class _GradientHeaderState extends State<GradientHeader> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 9))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.vertical(bottom: Radius.circular(widget.radius)),
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: widget.gradient),
        child: Stack(children: [
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _c,
              builder: (_, __) => CustomPaint(painter: _Bubbles(_c.value)),
            ),
          ),
          widget.child,
        ]),
      ),
    );
  }
}

class _Bubbles extends CustomPainter {
  _Bubbles(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = Colors.white.withValues(alpha: 0.14);
    final a = t * 2 * math.pi;
    canvas.drawCircle(Offset(size.width * 0.86 + 10 * math.cos(a), size.height * 0.05 + 8 * math.sin(a)), size.width * 0.28, p);
    canvas.drawCircle(Offset(size.width * 0.02 + 8 * math.sin(a), size.height * 0.78 + 10 * math.cos(a)), size.width * 0.13, p);
    canvas.drawCircle(Offset(size.width * 0.7 + 6 * math.cos(a + 1), size.height * 0.85 + 6 * math.sin(a)), size.width * 0.05,
        Paint()..color = Colors.white.withValues(alpha: 0.2));
  }

  @override
  bool shouldRepaint(_Bubbles old) => old.t != t;
}

/// Titre de section avec action à droite.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.action, this.onAction});

  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
        if (action != null)
          GestureDetector(
            onTap: onAction,
            child: Text(action!, style: const TextStyle(color: SafeLensColors.orange, fontWeight: FontWeight.w700, fontSize: 13)),
          ),
      ]);
}
