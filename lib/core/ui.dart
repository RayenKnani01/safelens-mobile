import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';

import 'motion.dart';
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
        onTap: enabled
            ? () {
                HapticFeedback.lightImpact();
                onPressed!();
              }
            : null,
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

/// En-tête d'écran : photo de site animée ([photo]), ou dégradé avec bulles.
class GradientHeader extends StatefulWidget {
  const GradientHeader({
    super.key,
    required this.child,
    this.radius = 36,
    this.gradient = SafeLensGradients.hero,
    this.photo,
    this.dust = Dust.sand,
    this.overlay = SafeLensGradients.photo,
    this.alignment = Alignment.center,
  });

  final Widget child;
  final double radius;
  final Gradient gradient;
  final String? photo;
  final Dust dust;
  final Gradient overlay;
  final Alignment alignment;

  @override
  State<GradientHeader> createState() => _GradientHeaderState();
}

class _GradientHeaderState extends State<GradientHeader> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 9));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.photo == null && Motion.ambient(context)) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Icônes claires dans la barre d'état tant que l'en-tête est dessous ; sombres une fois qu'il a défilé.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: ClipRRect(
      borderRadius: BorderRadius.vertical(bottom: Radius.circular(widget.radius)),
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: widget.gradient),
        child: Stack(children: [
          Positioned.fill(
            child: widget.photo != null
                ? PhotoBackdrop(photo: widget.photo!, dust: widget.dust, overlay: widget.overlay, alignment: widget.alignment)
                : AnimatedBuilder(
                    animation: _c,
                    builder: (_, __) => CustomPaint(painter: _Bubbles(_c.value)),
                  ),
          ),
          widget.child,
        ]),
      ),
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

/// Barre d'écran repliable sur une photo de site : grand titre, puis barre simple au défilement.
class PhotoAppBar extends StatelessWidget {
  const PhotoAppBar({super.key, required this.title, this.subtitle, required this.photo, this.dust = Dust.sand, this.alignment = Alignment.center});

  final String title;
  final String? subtitle;
  final String photo;
  final Dust dust;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => SliverAppBar(
        pinned: true,
        expandedHeight: 176,
        backgroundColor: SafeLensColors.ink,
        foregroundColor: Colors.white,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(bottom: Radius.circular(28))),
        flexibleSpace: LayoutBuilder(builder: (context, c) {
          final top = MediaQuery.paddingOf(context).top;
          final open = ((c.maxHeight - top - kToolbarHeight) / (176 - kToolbarHeight)).clamp(0.0, 1.0);
          return ClipRRect(
            borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
            child: Stack(fit: StackFit.expand, children: [
            PhotoBackdrop(photo: photo, dust: dust, overlay: SafeLensGradients.photoViolet, alignment: alignment, parallax: false),
            PositionedDirectional(
              start: 20 + 36 * (1 - open),
              end: 20,
              bottom: 14 + 6 * open,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white, fontSize: 18 + 8 * open, fontWeight: FontWeight.w800)),
                if (subtitle != null && open > 0.35)
                  Opacity(
                    opacity: ((open - 0.35) / 0.65).clamp(0.0, 1.0),
                    child: Text(subtitle!,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xF2FFFFFF), fontSize: 14)),
                  ),
              ]),
            ),
          ]));
        }),
      );
}

/// Cartes fantômes pendant le chargement d'une liste.
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.count = 4, this.height = 84});

  final int count;
  final double height;

  @override
  Widget build(BuildContext context) {
    Widget bar(double w, [double h = 11]) =>
        Container(width: w, height: h, decoration: BoxDecoration(color: SafeLensColors.line, borderRadius: BorderRadius.circular(6)));
    final list = Column(children: [
      for (var i = 0; i < count; i++)
        Container(
          height: height,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: SafeLensColors.card, borderRadius: BorderRadius.circular(22), boxShadow: SafeLensShadows.card),
          child: Row(children: [
            Container(
                width: height - 28,
                height: height - 28,
                decoration: BoxDecoration(color: SafeLensColors.line, borderRadius: BorderRadius.circular(16))),
            const SizedBox(width: 14),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                bar(i.isEven ? 170 : 140, 13),
                const SizedBox(height: 10),
                bar(i.isEven ? 100 : 120),
              ]),
            ),
          ]),
        ),
    ]);
    final padded = Padding(key: const Key('skeleton'), padding: const EdgeInsets.fromLTRB(16, 16, 16, 0), child: list);
    if (!Motion.loops(context)) return padded;
    return padded.animate(onPlay: (c) => c.repeat()).shimmer(duration: 1300.ms, color: Colors.white70);
  }
}

/// Liste vide ou erreur : une photo ronde, une icône qui flotte et une phrase.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.text, this.photo = Photos.dunes, this.action, this.onAction});

  final IconData icon;
  final String text;
  final String photo;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final badge = Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: SafeLensShadows.card),
      child: Icon(icon, size: 26, color: SafeLensColors.readable(SafeLensColors.orange)),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 28, 32, 28),
      child: Column(children: [
        SizedBox(
          width: 150,
          height: 142,
          child: Stack(alignment: Alignment.topCenter, children: [
            ClipOval(
              child: SizedBox(
                width: 128,
                height: 128,
                child: PhotoBackdrop(photo: photo, parallax: false, overlay: const LinearGradient(colors: [Color(0x330E1636), Color(0x336D4AFF)])),
              ),
            ),
            PositionedDirectional(
              end: 4,
              bottom: 0,
              child: Motion.ambient(context)
                  ? badge.animate(onPlay: (c) => c.repeat(reverse: true)).moveY(begin: 0, end: -6, duration: 1500.ms, curve: Curves.easeInOut)
                  : badge,
            ),
          ]),
        ).animate().scale(begin: const Offset(0.85, 0.85), duration: 450.ms, curve: Curves.easeOutBack).fadeIn(),
        const SizedBox(height: 14),
        Text(text, textAlign: TextAlign.center, style: const TextStyle(color: SafeLensColors.muted, height: 1.45)),
        if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
      ]),
    );
  }
}
