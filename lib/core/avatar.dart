import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'theme.dart';

/// Photo de profil, ou les initiales. Décorative : le nom est toujours écrit à côté.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, this.photo, this.size = 48});

  final String name;
  final Uint8List? photo;
  final double size;

  @override
  Widget build(BuildContext context) {
    final letters = name.trim().split(RegExp(r'\s+')).take(2).map((w) => w.isEmpty ? '' : w[0].toUpperCase()).join();
    final initials = isIos
        ? Text(letters, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: size * 0.38))
        : ShaderMask(
            shaderCallback: (r) => SafeLensGradients.hero.createShader(r),
            child: Text(letters, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: size * 0.355)),
          );
    final p = photo;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isIos ? null : Colors.white,
          gradient: isIos ? SafeLensGradients.hero : null,
          shape: BoxShape.circle,
          border: isIos ? null : Border.all(color: Colors.white.withValues(alpha: 0.6), width: 3),
        ),
        // La taille du texte du téléphone agrandirait les initiales hors du cercle.
        child: MediaQuery.withNoTextScaling(
          child: p == null
              ? initials
              : ClipOval(
                  child: Image.memory(
                    p,
                    width: size,
                    height: size,
                    // Même taille partout : l'image déjà lue sert à tous les écrans, sans cercle vide en changeant d'onglet.
                    cacheWidth: 256,
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.medium,
                    gaplessPlayback: true,
                    frameBuilder: (_, image, frame, __) => frame == null ? Center(child: initials) : image,
                    errorBuilder: (_, __, ___) => Center(child: initials),
                  ),
                ),
        ),
      ),
    );
  }
}
