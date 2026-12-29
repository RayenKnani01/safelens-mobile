import 'package:flutter/material.dart';

/// Logo illustré avec le nom, version blanche : toujours posé sur un fond sombre. Il rapetisse si la place manque.
class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, required this.height});

  final double height;

  // Le nom se lit de gauche à droite, même quand l'application est en arabe.
  @override
  Widget build(BuildContext context) => Image.asset('assets/logo/logo_white.png', height: height, fit: BoxFit.contain, alignment: AlignmentDirectional.centerStart, semanticLabel: 'DerrickSafe');
}

/// Le bouclier seul, pour l'écran de démarrage. À partir de 48 points : plus petit, la scène ne se lit plus.
class BrandSymbol extends StatelessWidget {
  const BrandSymbol({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => Image.asset('assets/logo/symbol_white.png', width: size, height: size, semanticLabel: 'DerrickSafe');
}
