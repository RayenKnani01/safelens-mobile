import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverScrollHeaderStretchConfiguration;
import 'package:flutter/services.dart';

import 'glass.dart';
import 'i18n.dart';
import 'theme.dart';

/// Barres du haut de l'iPhone (iOS 26) : pas de fond, des boutons ronds en verre, et le contenu qui s'efface dessous.
const double _bar = 54;

/// Retour, ou fermer pour une page montée du bas. Rien sur la première page.
Widget? glassLeading(BuildContext context) {
  final route = ModalRoute.of(context);
  if (!(route?.impliesAppBarDismissal ?? false)) return null;
  final modal = route is PageRoute && route.fullscreenDialog;
  return GlassButton(
    icon: modal ? Icons.close_rounded : Icons.arrow_back_rounded,
    label: modal ? tr('Fermer') : MaterialLocalizations.of(context).backButtonTooltip,
    onTap: () => Navigator.maybePop(context),
  );
}

Widget _toolbar({Widget? leading, Widget? middle, Widget? trailing}) => SizedBox(
      height: _bar,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: NavigationToolbar(leading: leading == null ? null : Center(widthFactor: 1, child: leading), middle: middle, trailing: trailing == null ? null : Center(widthFactor: 1, child: trailing), middleSpacing: 12),
      ),
    );

Widget _smallTitle(String text, {Color? color}) => Text(text,
    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: color ?? SafeLensColors.ink, letterSpacing: SafeLensTheme.tracking(17)));

/// Barre d'une page : titre au centre. Sur Android, la barre Material habituelle.
class TopBar extends StatefulWidget implements PreferredSizeWidget {
  const TopBar({super.key, this.title = '', this.leading, this.actions = const [], this.color});

  final String title;

  /// Fond plein et texte blanc : une urgence se reconnaît au premier coup d'œil.
  final Color? color;

  /// iPhone seulement ; par défaut, retour ou fermer.
  final Widget? leading;
  final List<Widget> actions;

  @override
  Size get preferredSize => Size.fromHeight(isIos ? _bar : kToolbarHeight);

  @override
  State<TopBar> createState() => _TopBarState();
}

class _TopBarState extends State<TopBar> {
  ScrollNotificationObserverState? _scroll;
  bool _under = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scroll?.removeListener(_onScroll);
    _scroll = isIos ? ScrollNotificationObserver.maybeOf(context) : null;
    _scroll?.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll?.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return;
    final under = n.metrics.extentBefore > 2;
    if (under != _under && mounted) setState(() => _under = under);
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color;
    if (!isIos) {
      return AppBar(
        title: Text(widget.title),
        actions: widget.actions.isEmpty ? null : widget.actions,
        backgroundColor: color,
        foregroundColor: color == null ? null : Colors.white,
        systemOverlayStyle: color == null ? null : SystemUiOverlayStyle.light,
        titleTextStyle: color == null ? null : Theme.of(context).appBarTheme.titleTextStyle?.copyWith(color: Colors.white),
      );
    }
    final top = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: color == null ? SafeLensTheme.statusBar : SystemUiOverlayStyle.light,
      child: Stack(clipBehavior: Clip.none, children: [
        if (color != null) Positioned.fill(child: ColoredBox(color: color)) else Positioned(
          left: 0,
          right: 0,
          top: top + _bar,
          child: AnimatedOpacity(opacity: _under ? 1 : 0, duration: const Duration(milliseconds: 150), child: const EdgeFade(height: 18, solid: 0.1)),
        ),
        Padding(
          padding: EdgeInsets.only(top: top),
          child: _toolbar(
            leading: widget.leading ?? glassLeading(context),
            middle: Semantics(header: true, child: _smallTitle(widget.title, color: color == null ? null : Colors.white)),
            trailing: widget.actions.isEmpty ? null : Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: widget.actions),
          ),
        ),
      ]),
    );
  }
}

/// Boutons du bas d'une page. Sur l'iPhone, pas de barre : le contenu s'efface derrière eux.
/// [bar] : fond de la barre sur Android, s'il y en a un. [rise] : hauteur du fondu au-dessus des boutons.
class BottomActions extends StatelessWidget {
  const BottomActions({super.key, required this.child, this.bar, this.rise = 26});

  final Widget child;
  final Decoration? bar;
  final double rise;

  @override
  Widget build(BuildContext context) {
    if (!isIos) return bar == null ? child : DecoratedBox(decoration: bar!, child: child);
    return Stack(clipBehavior: Clip.none, children: [
      Positioned(left: 0, right: 0, top: -rise, bottom: 0, child: const _BottomVeil()),
      child,
    ]);
  }
}

class _BottomVeil extends StatelessWidget {
  const _BottomVeil();

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, c) => EdgeFade(height: c.maxHeight, bottom: true, solid: (1 - 34 / c.maxHeight).clamp(0.0, 1.0)));
}

/// Grand titre. Sur une page ouverte depuis une autre, il passe sous la barre au défilement et réapparaît en petit au centre.
/// Sur un onglet, sans bouton de retour, il partage la ligne des boutons et y reste.
class LargeTitle extends StatelessWidget {
  const LargeTitle({super.key, required this.title, this.subtitle, this.trailing});

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context);
    final top = MediaQuery.paddingOf(context).top;
    final leading = glassLeading(context);
    return SliverPersistentHeader(
      pinned: true,
      delegate: _LargeTitle(
        top: top,
        block: (leading == null ? 0 : scale.scale(34) * 1.25) + (subtitle == null ? 0 : scale.scale(15) * 1.45) + (leading == null && subtitle == null ? 4 : 12),
        title: title,
        subtitle: subtitle,
        leading: leading,
        trailing: trailing,
      ),
    );
  }
}

class _LargeTitle extends SliverPersistentHeaderDelegate {
  _LargeTitle({required this.top, required this.block, required this.title, required this.subtitle, required this.leading, required this.trailing});

  final double top;

  /// Hauteur du grand titre et de sa ligne.
  final double block;
  final String title;
  final String? subtitle;
  final Widget? leading, trailing;

  @override
  double get minExtent => top + _bar;

  @override
  double get maxExtent => minExtent + block;

  /// Tiré vers le bas, le titre suit le doigt pendant que les boutons restent en place.
  @override
  OverScrollHeaderStretchConfiguration get stretchConfiguration => OverScrollHeaderStretchConfiguration();

  @override
  bool shouldRebuild(_LargeTitle old) => true;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final inline = leading == null;
    final gone = (shrinkOffset / block).clamp(0.0, 1.0);
    final under = ((shrinkOffset - block) / 10).clamp(0.0, 1.0);
    final small = ((gone - 0.72) / 0.28).clamp(0.0, 1.0);
    final big = (1 - gone * 1.5).clamp(0.0, 1.0);
    final large = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Semantics(
        header: true,
        child: Text(title, maxLines: 1, style: TextStyle(fontFamily: SafeLensTheme.display, fontSize: 34, height: 1.2, fontWeight: FontWeight.w700, color: SafeLensColors.ink, letterSpacing: SafeLensTheme.tracking(34))),
      ),
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SafeLensTheme.statusBar,
      child: LayoutBuilder(builder: (context, c) {
        final pull = math.max(0.0, c.maxHeight - maxExtent);
        return SizedBox(
          height: c.maxHeight,
          child: Stack(clipBehavior: Clip.none, children: [
            if (under > 0) Positioned(left: 0, right: 0, top: 0, child: EdgeFade(height: minExtent + 22, solid: (top + (inline ? 52 : 42)) / (minExtent + 22), opacity: under)),
            PositionedDirectional(
              start: 20,
              end: 20,
              bottom: 8,
              child: Opacity(
                opacity: big,
                child: Transform.scale(
                  scale: 1 + math.min(pull, 120) / 1500,
                  alignment: AlignmentDirectional.bottomStart.resolve(Directionality.of(context)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    if (!inline) large,
                    if (subtitle != null) Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: SafeLensColors.muted, fontSize: 15, height: 1.35)),
                  ]),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: top,
              child: inline ? SizedBox(
                height: _bar,
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 16, 0),
                  child: Row(children: [Expanded(child: Align(alignment: AlignmentDirectional.centerStart, child: large)), if (trailing != null) ...[const SizedBox(width: 12), trailing!]]),
                ),
              ) : _toolbar(
                leading: leading,
                trailing: trailing,
                middle: small == 0 ? null : ExcludeSemantics(child: Opacity(opacity: small, child: _smallTitle(title))),
              ),
            ),
          ]),
        );
      }),
    );
  }
}
