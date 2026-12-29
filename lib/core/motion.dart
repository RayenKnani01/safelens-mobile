import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import 'adaptive.dart';
import 'i18n.dart';
import 'theme.dart';

/// Réglages communs des animations.
///
/// - « Réduire les animations » du téléphone : tout est fixe.
/// - Mode gants (terrain) : les fonds ne bougent plus, pour la lisibilité au soleil et la batterie.
class Motion {
  /// Mis à false dans les tests : une animation sans fin empêcherait `pumpAndSettle` de finir.
  static bool loopsEnabled = true;

  /// Le téléphone demande moins d'animations. « Réduire les animations » de l'iPhone n'est pas dans MediaQuery :
  /// il faut lire les deux réglages.
  static bool get still {
    final f = WidgetsBinding.instance.platformDispatcher.accessibilityFeatures;
    return f.disableAnimations || f.reduceMotion;
  }

  static bool reduced(BuildContext context) => still || (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  /// Animations en boucle utiles (progression, analyse en cours).
  static bool loops(BuildContext context) => loopsEnabled && !reduced(context);

  /// Mouvement décoratif des fonds.
  static bool ambient(BuildContext context) => loops(context) && !AppSettings.instance.gloves;
}

/// Ressorts à la manière d'Apple. [damping] : 1 = aucun rebond. [response] : vivacité, en secondes.
/// Rebond réservé à ce que le doigt a lancé ; ce qui apparaît seul n'en a pas.
class Springs {
  static SpringDescription of({double damping = 1, double response = 0.35}) =>
      SpringDescription.withDampingRatio(mass: 1, stiffness: math.pow(2 * math.pi / response, 2).toDouble(), ratio: damping);

  /// Distance encore parcourue par un objet lâché à la vitesse [v].
  static double project(double v, [double d = 0.99]) => (v / 1000) * d / (1 - d);

  /// Au-delà d'une limite, l'objet résiste de plus en plus au lieu de s'arrêter net.
  static double rubber(double over, double size, [double c = 0.55]) => (over * size * c) / (size + c * over.abs());
}

/// Ressort sans rebond, sous forme de courbe, pour les feuilles, menus et questions. Au retour, il repart d'où il est.
class SpringCurve extends Curve {
  const SpringCurve([this.stiffness = 9]);

  final double stiffness;

  double _raw(double t) => 1 - math.exp(-stiffness * t) * (1 + stiffness * t);

  @override
  double transformInternal(double t) => _raw(t) / _raw(1);
}

/// Photos de fond (crédits : assets/images/CREDITS.txt).
class Photos {
  static const platform = 'assets/images/bg_platform.jpg';
  static const flare = 'assets/images/bg_flare.jpg';
  static const rig = 'assets/images/bg_rig.jpg';
  static const pumpjack = 'assets/images/bg_pumpjack.jpg';
  static const dunes = 'assets/images/bg_dunes.jpg';

  static const tallPlatform = 'assets/images/tall_platform.jpg';
  static const tallPumpjack = 'assets/images/tall_pumpjack.jpg';
  static const tallFlare = 'assets/images/tall_flare.jpg';

  static const all = [platform, flare, rig, pumpjack, dunes, tallPlatform, tallPumpjack, tallFlare];
}

/// Ce qui flotte devant la photo.
enum Dust { none, sand, embers }

/// Photo vivante : zoom lent, parallaxe au défilement, sable ou étincelles, voile aux couleurs DerrickSafe.
/// Le voile est le plus sombre du côté du texte (début de ligne) pour garder un contraste suffisant.
class PhotoBackdrop extends StatefulWidget {
  const PhotoBackdrop({
    super.key,
    required this.photo,
    this.dust = Dust.sand,
    this.overlay = SafeLensGradients.photo,
    this.alignment = Alignment.center,
    this.parallax = true,
  });

  final String photo;
  final Dust dust;
  final Gradient overlay;
  final Alignment alignment;
  final bool parallax;

  @override
  State<PhotoBackdrop> createState() => _PhotoBackdropState();
}

class _PhotoBackdropState extends State<PhotoBackdrop> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 28), value: 0.12);
  ScrollPosition? _scroll;
  bool _moving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scroll = widget.parallax ? Scrollable.maybeOf(context)?.position : null;
    _moving = Motion.ambient(context);
    if (_moving && !_c.isAnimating) {
      _c.repeat();
    } else if (!_moving && _c.isAnimating) {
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
    final image = Image.asset(
      widget.photo,
      fit: BoxFit.cover,
      alignment: widget.alignment,
      excludeFromSemantics: true,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => const DecoratedBox(decoration: BoxDecoration(gradient: SafeLensGradients.hero)),
    );
    return RepaintBoundary(
      child: ClipRect(
        child: Stack(fit: StackFit.expand, children: [
          const ColoredBox(color: SafeLensColors.night),
          AnimatedBuilder(
            animation: Listenable.merge([_c, if (_scroll != null) _scroll]),
            child: image,
            builder: (_, child) {
              final a = _c.value * 2 * math.pi;
              final s = _scroll;
              final down = s != null && s.hasPixels && !Motion.reduced(context) ? s.pixels.clamp(0.0, 400.0) * 0.35 : 0.0;
              return Transform.translate(
                offset: Offset(6 * math.cos(a), down),
                child: Transform.scale(scale: 1.10 + 0.05 * math.sin(a), child: child),
              );
            },
          ),
          DecoratedBox(decoration: BoxDecoration(gradient: widget.overlay)),
          if (_moving && widget.dust != Dust.none)
            AnimatedBuilder(
              animation: _c,
              builder: (_, __) => CustomPaint(painter: DustPainter(_c.value, widget.dust)),
            ),
        ]),
      ),
    );
  }
}

/// Sable poussé par le vent, ou étincelles qui montent. Chaque grain boucle sans saut (nombre entier de tours).
class DustPainter extends CustomPainter {
  DustPainter(this.t, this.dust);

  final double t;
  final Dust dust;

  static final _grains = List.generate(26, (i) {
    final r = math.Random(i * 7919 + 3);
    return (x: r.nextDouble(), y: r.nextDouble(), size: 0.6 + r.nextDouble() * 1.6, laps: 2 + r.nextInt(4), phase: r.nextDouble());
  });

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..strokeCap = StrokeCap.round;
    for (final g in _grains) {
      final u = (g.phase + t * g.laps) % 1;
      final fade = math.sin(u * math.pi); // apparaît puis disparaît
      if (dust == Dust.sand) {
        final x = (u * 1.2 - 0.1) * size.width;
        final y = (g.y + 0.03 * math.sin(u * 4 * math.pi)) * size.height;
        p
          ..color = const Color(0xFFFFE3BF).withValues(alpha: 0.42 * fade)
          ..strokeWidth = g.size;
        canvas.drawLine(Offset(x, y), Offset(x + 9 * g.size, y - 1), p);
      } else {
        final x = (g.x + 0.05 * math.sin(u * 3 * math.pi + g.phase * 6)) * size.width;
        final y = (1.05 - u * 1.1) * size.height;
        p.color = Color.lerp(const Color(0xFFFFC65C), SafeLensColors.orange, u)!.withValues(alpha: 0.75 * fade);
        canvas.drawCircle(Offset(x, y), g.size, p);
      }
    }
  }

  @override
  bool shouldRepaint(DustPainter old) => old.t != t || old.dust != dust;
}

/// Transition entre écrans : la page monte légèrement en apparaissant, la précédente recule.
class SafeLensPageTransitions extends PageTransitionsBuilder {
  const SafeLensPageTransitions();

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    if (Motion.reduced(context)) return child;
    final enter = animation.drive(CurveTween(curve: Curves.easeOutCubic));
    final leave = secondaryAnimation.drive(CurveTween(curve: Curves.easeOutCubic));
    return ScaleTransition(
      scale: leave.drive(Tween(begin: 1, end: 0.96)),
      child: FadeTransition(
        opacity: animation.drive(CurveTween(curve: const Interval(0, 0.6, curve: Curves.easeOut))),
        child: SlideTransition(position: enter.drive(Tween(begin: const Offset(0, 0.06), end: Offset.zero)), child: child),
      ),
    );
  }
}

/// Ouvre une page « depuis » la carte touchée : la carte s'agrandit jusqu'à remplir l'écran, et l'inverse au retour.
Future<T?> openFrom<T>(BuildContext card, WidgetBuilder builder, {double radius = 22, bool modal = false}) {
  final nav = Navigator.of(card);
  // iPhone : transition du système, avec le retour en glissant depuis le bord.
  if (isIos) return nav.push<T>(appRoute<T>(builder, modal: modal));
  final box = card.findRenderObject();
  final root = nav.overlay?.context.findRenderObject();
  if (Motion.reduced(card) || box is! RenderBox || !box.hasSize || root is! RenderBox) {
    return nav.push<T>(MaterialPageRoute<T>(builder: builder));
  }
  final from = box.localToGlobal(Offset.zero, ancestor: root) & box.size;
  return nav.push<T>(PageRouteBuilder<T>(
    transitionDuration: const Duration(milliseconds: 440),
    reverseTransitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (context, _, __) => builder(context),
    transitionsBuilder: (_, a, __, child) => _GrowFrom(animation: a, from: from, radius: radius, color: SafeLensColors.background, child: child),
  ));
}

class _GrowFrom extends StatelessWidget {
  const _GrowFrom({required this.animation, required this.from, required this.radius, required this.color, required this.child});

  final Animation<double> animation;
  final Rect from;
  final double radius;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, c) {
          final full = Offset.zero & c.biggest;
          return AnimatedBuilder(
            animation: animation,
            child: child,
            builder: (_, page) {
              final t = Curves.easeInOutCubicEmphasized.transform(animation.value);
              return Stack(children: [
                Positioned.fill(child: IgnorePointer(child: ColoredBox(color: SafeLensColors.night.withValues(alpha: 0.28 * t)))),
                Positioned.fromRect(
                  rect: Rect.lerp(from, full, t)!,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(radius * (1 - t)),
                    child: ColoredBox(
                      color: color,
                      child: OverflowBox(
                        alignment: Alignment.topCenter,
                        minWidth: full.width,
                        maxWidth: full.width,
                        minHeight: full.height,
                        maxHeight: full.height,
                        child: Opacity(opacity: ((t - 0.1) / 0.5).clamp(0.0, 1.0), child: page),
                      ),
                    ),
                  ),
                ),
              ]);
            },
          );
        },
      );
}
