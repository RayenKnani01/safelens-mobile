import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'device.dart';
import 'icons.dart';
import 'theme.dart';
import 'ui.dart';

/// « Réduire la transparence » de l'iPhone. Flutter ne le transmet pas : on le demande au téléphone au démarrage et à chaque retour dans l'application.
class Transparency {
  static final reduced = ValueNotifier<bool>(false);

  static Future<void> refresh() async => reduced.value = await Device.reduceTransparency();
}

/// Verre d'iOS 26 : ce qui passe dessous reste visible, flou et plus vif, avec un reflet sur le bord.
/// Réservé à ce qui flotte (barres, boutons, feuilles), jamais une couche de verre sur une autre.
/// Il devient plein avec « Réduire la transparence » ou « Augmenter le contraste ».
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius = 999, this.thick = false, this.color, this.shadow = true});

  final Widget child;
  final double radius;

  /// Grande surface avec du texte (feuille, menu, question) : plus opaque, ombre plus profonde.
  final bool thick;

  /// Couleur pleine : bouton principal.
  final Color? color;
  final bool shadow;

  static Color fill({required bool thick, required bool solid}) {
    final dark = SafeLensColors.dark;
    final base = dark ? (thick ? const Color(0xFF1C1C1E) : const Color(0xFF232326)) : (thick ? const Color(0xFFF7F7FA) : Colors.white);
    return solid ? base : base.withValues(alpha: thick ? (dark ? 0.9 : 0.88) : (dark ? 0.7 : 0.72));
  }

  /// Couleurs renforcées de 60 % : le flou seul donnerait un gris terne.
  static const _vivid = ColorFilter.matrix(<double>[
    1.4722, -0.4291, -0.0432, 0, 0, //
    -0.1278, 1.1709, -0.0432, 0, 0, //
    -0.1278, -0.4291, 1.5568, 0, 0, //
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: Transparency.reduced,
        child: child,
        builder: (context, reduced, child) {
          final dark = SafeLensColors.dark;
          final contrast = MediaQuery.maybeHighContrastOf(context) ?? false;
          final solid = reduced || contrast;
          final round = BorderRadius.circular(radius);
          final body = CustomPaint(
            foregroundPainter: _Rim(radius: radius, dark: dark, contrast: contrast, tinted: color != null),
            child: ColoredBox(color: color ?? fill(thick: thick, solid: solid), child: child),
          );
          final sigma = thick ? 30.0 : 18.0;
          return DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: round,
              boxShadow: [
                if (shadow) BoxShadow(color: Colors.black.withValues(alpha: dark ? 0.45 : (thick ? 0.18 : 0.12)), blurRadius: thick ? 40 : 22, offset: Offset(0, thick ? 12 : 6)),
              ],
            ),
            child: ClipRRect(
              borderRadius: round,
              child: solid || color != null
                  ? body
                  : BackdropFilter(filter: ImageFilter.compose(outer: _vivid, inner: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma)), child: body),
            ),
          );
        },
      );
}

/// Reflet du bord : vif en haut à gauche, puis en bas à droite, presque absent entre les deux.
class _Rim extends CustomPainter {
  _Rim({required this.radius, required this.dark, required this.contrast, required this.tinted});

  final double radius;
  final bool dark, contrast, tinted;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(0.5);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    if (contrast) {
      p.color = SafeLensColors.ink;
    } else {
      final k = tinted ? 0.45 : (dark ? 0.34 : 1.0);
      p.shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [for (final a in [1.0, 0.22, 0.12, 0.6]) Colors.white.withValues(alpha: a * k)],
        stops: const [0, 0.35, 0.65, 1],
      ).createShader(rect);
    }
    canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)), p);
  }

  @override
  bool shouldRepaint(_Rim old) => old.radius != radius || old.dark != dark || old.contrast != contrast || old.tinted != tinted;
}

/// Bouton rond en verre : retour, fermer, cloche. 44 points, la taille minimale d'une zone tactile.
class GlassButton extends StatelessWidget {
  const GlassButton({super.key, required this.icon, required this.label, required this.onTap, this.color, this.iconColor, this.size = 44});

  final IconData icon;

  /// Lu par VoiceOver : un bouton sans texte doit dire ce qu'il fait.
  final String label;
  final VoidCallback? onTap;
  final Color? color;
  final Color? iconColor;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: onTap != null,
        label: label,
        onTap: onTap,
        excludeSemantics: true,
        child: Pressable(
          onTap: onTap,
          scale: 0.92,
          child: Opacity(
            opacity: onTap == null ? 0.45 : 1,
            child: Glass(
              color: color,
              child: SizedBox.square(dimension: size, child: Center(child: AppIcon(icon, size: size * 0.48, color: iconColor ?? (color == null ? SafeLensColors.ink : Colors.white)))),
            ),
          ),
        ),
      );
}

/// Bouton de texte en verre, à côté du titre.
class GlassPill extends StatelessWidget {
  const GlassPill({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        onTap: onTap,
        excludeSemantics: true,
        child: Pressable(
          onTap: onTap,
          child: Glass(
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                widthFactor: 1,
                child: Text(label, maxLines: 1, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: SafeLensColors.ink)),
              ),
            ),
          ),
        ),
      );
}

/// Bord doux : le contenu s'efface en passant sous la barre, au lieu d'être coupé net.
class EdgeFade extends StatelessWidget {
  const EdgeFade({super.key, required this.height, this.solid = 0.6, this.opacity = 1, this.bottom = false});

  final double height;

  /// Part de la hauteur presque pleine, derrière le titre.
  final double solid;
  final double opacity;

  /// Au bas de l'écran : le fondu va vers le haut.
  final bool bottom;

  @override
  Widget build(BuildContext context) {
    final c = SafeLensColors.background;
    return IgnorePointer(
      child: SizedBox(
        height: height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: bottom ? Alignment.bottomCenter : Alignment.topCenter,
              end: bottom ? Alignment.topCenter : Alignment.bottomCenter,
              colors: [c.withValues(alpha: 0.985 * opacity), c.withValues(alpha: 0.96 * opacity), c.withValues(alpha: 0)],
              stops: [0, solid, 1],
            ),
          ),
        ),
      ),
    );
  }
}
