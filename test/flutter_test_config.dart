import 'dart:async';

import 'package:safelens_mobile/core/motion.dart';

/// Chargé avant chaque fichier de test : pas d'animation sans fin, sinon `pumpAndSettle` ne finit jamais.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  Motion.loopsEnabled = false;
  await testMain();
}
