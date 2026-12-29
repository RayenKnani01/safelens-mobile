import 'package:flutter/widgets.dart';
import 'package:flutter_animate/flutter_animate.dart';

import 'motion.dart';

/// Animations d'apparition. Avec « Réduire les animations », il ne reste que les fondus :
/// ce qui glisse, grandit ou tremble apparaît sur place.
export 'package:flutter_animate/flutter_animate.dart' hide SlideEffectExtensions, ScaleEffectExtensions, ShakeEffectExtensions, MoveEffectExtensions;

extension CalmMoves<T extends AnimateManager<T>> on T {
  T _moving(Effect<dynamic> Function() effect) => Motion.still ? this : addEffect(effect());

  T slideX({Duration? delay, Duration? duration, Curve? curve, required double begin}) =>
      _moving(() => SlideEffect(delay: delay, duration: duration, curve: curve, begin: Offset(begin, 0), end: Offset.zero));

  T slideY({Duration? delay, Duration? duration, Curve? curve, required double begin}) =>
      _moving(() => SlideEffect(delay: delay, duration: duration, curve: curve, begin: Offset(0, begin), end: Offset.zero));

  T scale({Duration? delay, Duration? duration, Curve? curve, Offset begin = Offset.zero}) =>
      _moving(() => ScaleEffect(delay: delay, duration: duration, curve: curve, begin: begin, end: const Offset(1, 1)));

  T scaleXY({Duration? delay, Duration? duration, Curve? curve, double begin = 1, required double end}) =>
      _moving(() => ScaleEffect(delay: delay, duration: duration, curve: curve, begin: Offset(begin, begin), end: Offset(end, end)));

  T moveY({Duration? delay, Duration? duration, Curve? curve, required double begin, required double end}) =>
      _moving(() => MoveEffect(delay: delay, duration: duration, curve: curve, begin: Offset(0, begin), end: Offset(0, end)));

  T shake({Duration? delay, Duration? duration, Curve? curve, double? hz, Offset? offset}) =>
      _moving(() => ShakeEffect(delay: delay, duration: duration, curve: curve, hz: hz, offset: offset));
}
