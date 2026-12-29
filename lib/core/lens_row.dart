import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/physics.dart';

import 'motion.dart';

/// Cases égales avec une pastille qui glisse : barre d'onglets et choix parmi 2 à 4 sur l'iPhone.
///
/// On touche une case, ou on fait glisser la pastille : elle suit le doigt, garde sa vitesse quand on la lâche et peut être
/// rattrapée en route. Sortir des bords la fait résister.
class LensRow extends StatefulWidget {
  const LensRow({super.key, required this.count, required this.index, required this.onChanged, required this.lens, required this.builder});

  final int count;

  /// Aucune case choisie : pas de pastille.
  final int? index;
  final ValueChanged<int>? onChanged;
  final Widget lens;

  /// [near] : 1 quand la pastille est sur la case, 0 quand elle en est loin.
  final Widget Function(BuildContext context, int i, double near) builder;

  @override
  State<LensRow> createState() => _LensRowState();
}

class _LensRowState extends State<LensRow> with TickerProviderStateMixin {
  /// Position de la pastille, en cases : 0 pour la première.
  late final _x = AnimationController.unbounded(vsync: this, value: (widget.index ?? 0).toDouble());
  late final _held = AnimationController(vsync: this, duration: const Duration(milliseconds: 140), reverseDuration: const Duration(milliseconds: 260));

  double _width = 1;
  bool _dragging = false;

  /// Écart entre le doigt et le centre de la pastille, gardé pendant tout le geste ; nul si elle doit d'abord le rejoindre.
  double? _grab;
  int _crossed = 0;

  double get _last => widget.count - 1.0;

  @override
  void didUpdateWidget(LensRow old) {
    super.didUpdateWidget(old);
    final i = widget.index;
    if (i == null || _dragging) return;
    if (old.index == null) {
      _x.value = i.toDouble();
    } else if (i != old.index) {
      _settle(i);
    }
  }

  @override
  void dispose() {
    _x.dispose();
    _held.dispose();
    super.dispose();
  }

  void _settle(int i, {double velocity = 0}) {
    if (Motion.reduced(context)) {
      _x.value = i.toDouble();
      return;
    }
    // Un rebond léger seulement si le doigt l'a lancée.
    final flung = velocity.abs() > 1;
    _x.animateWith(SpringSimulation(Springs.of(damping: flung ? 0.8 : 1, response: 0.32), _x.value, i.toDouble(), flung ? velocity : _x.velocity));
  }

  /// Position du doigt, en cases.
  double _slot(double dx) {
    final raw = dx / _width * widget.count - 0.5;
    return Directionality.of(context) == TextDirection.rtl ? _last - raw : raw;
  }

  double _bounded(double x) {
    if (x < 0) return -Springs.rubber(-x, 1, 0.35);
    if (x > _last) return _last + Springs.rubber(x - _last, 1, 0.35);
    return x;
  }

  void _choose(int i) {
    if (i == widget.index) return;
    HapticFeedback.selectionClick();
    widget.onChanged!(i);
  }

  void _start(DragStartDetails d) {
    if (widget.index == null) return;
    _dragging = true;
    final off = _slot(d.localPosition.dx) - _x.value;
    _grab = off.abs() <= 0.6 ? off : null;
    _crossed = _x.value.round();
    if (!Motion.reduced(context)) _held.forward();
  }

  void _move(DragUpdateDetails d) {
    if (!_dragging) return;
    final finger = _slot(d.localPosition.dx);
    final grab = _grab;
    if (grab != null || Motion.reduced(context)) {
      _x.value = _bounded(finger - (grab ?? 0));
    } else {
      // Le doigt s'est posé ailleurs : la pastille le rejoint, puis le suit au plus près.
      final to = _bounded(finger);
      if ((to - _x.value).abs() < 0.06) {
        _grab = finger - _x.value;
      } else {
        _x.animateWith(SpringSimulation(Springs.of(response: 0.16), _x.value, to, _x.velocity));
      }
    }
    final over = finger.round().clamp(0, widget.count - 1);
    if (over != _crossed) {
      _crossed = over;
      HapticFeedback.selectionClick();
    }
  }

  void _end([DragEndDetails? d]) {
    if (!_dragging) return;
    _dragging = false;
    _held.reverse();
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final v = (d?.primaryVelocity ?? 0) / _width * widget.count * (rtl ? -1 : 1);
    final from = d == null ? _x.value : _slot(d.localPosition.dx) - (_grab ?? 0);
    final to = d == null ? widget.index! : (from + Springs.project(v)).round().clamp(0, widget.count - 1);
    _settle(to, velocity: v);
    if (to != widget.index) widget.onChanged!(to);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        _width = c.maxWidth;
        final on = widget.onChanged != null;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapUp: on ? (d) => _choose(_slot(d.localPosition.dx).round().clamp(0, widget.count - 1)) : null,
          onHorizontalDragStart: on ? _start : null,
          onHorizontalDragUpdate: on ? _move : null,
          onHorizontalDragEnd: on ? _end : null,
          onHorizontalDragCancel: on ? _end : null,
          child: AnimatedBuilder(
            animation: Listenable.merge([_x, _held]),
            builder: (context, _) => Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
              if (widget.index != null)
                Positioned.fill(
                  child: Align(
                    alignment: AlignmentDirectional(widget.count == 1 ? 0 : -1 + 2 * _x.value / _last, 0),
                    child: FractionallySizedBox(
                      widthFactor: 1 / widget.count,
                      heightFactor: 1,
                      child: Transform.scale(scale: 1 + 0.07 * _held.value, child: widget.lens),
                    ),
                  ),
                ),
              Row(children: [
                for (var i = 0; i < widget.count; i++)
                  Expanded(
                    child: Semantics(
                      container: true,
                      button: true,
                      selected: i == widget.index,
                      inMutuallyExclusiveGroup: true,
                      onTap: on ? () => _choose(i) : null,
                      child: widget.builder(context, i, widget.index == null ? 0 : math.max(0, 1 - (_x.value - i).abs())),
                    ),
                  ),
              ]),
            ]),
          ),
        );
      });
}
