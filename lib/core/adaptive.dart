import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'glass.dart';
import 'i18n.dart';
import 'icons.dart';
import 'lens_row.dart';
import 'motion.dart';
import 'theme.dart';
import 'ui.dart';

/// Commandes qui prennent la forme de la plateforme : Apple sur iPhone, Material ailleurs.

/// Page suivante. [modal] : tâche à part (nouveau signalement), qui monte du bas sur iPhone.
Route<T> appRoute<T>(WidgetBuilder builder, {bool modal = false}) =>
    isIos ? CupertinoPageRoute<T>(builder: builder, fullscreenDialog: modal) : MaterialPageRoute<T>(builder: builder, fullscreenDialog: modal);

/// Voile derrière une feuille, un menu ou une question. Léger : le verre laisse voir d'où l'on vient.
Color get glassBarrier => Colors.black.withValues(alpha: SafeLensColors.dark ? 0.5 : 0.24);

/// Ouverture d'un élément de verre : ressort sans rebond ; un simple fondu si le téléphone demande moins d'animations.
/// [from] : le point d'où il sort et où il retourne.
class _Emerge extends StatelessWidget {
  const _Emerge({required this.animation, required this.child, this.from = Alignment.center, this.small = 0.9});

  final Animation<double> animation;
  final Alignment from;
  final double small;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final fade = FadeTransition(opacity: animation.drive(CurveTween(curve: const Interval(0, 0.45, curve: Curves.easeOut))), child: child);
    if (Motion.reduced(context)) return fade;
    return ScaleTransition(alignment: from, scale: animation.drive(CurveTween(curve: const SpringCurve())).drive(Tween(begin: small, end: 1)), child: fade);
  }
}

/// Question avec Annuler et une action.
Future<bool> confirmDialog(BuildContext context, {required String title, required String text, required String action, bool danger = false}) async {
  final bool? ok;
  if (isIos) {
    ok = await showGeneralDialog<bool>(
      context: context,
      barrierColor: glassBarrier,
      transitionDuration: const Duration(milliseconds: 380),
      pageBuilder: (ctx, _, __) => GlassAlert(title: title, text: text, action: action, danger: danger),
      transitionBuilder: (_, a, __, child) => _Emerge(animation: a, child: child),
    );
  } else {
    ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Annuler'))),
          TextButton(key: const Key('confirm'), onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ),
    );
  }
  return ok ?? false;
}

/// Question d'iOS 26 : texte aligné au début, deux boutons en gélule.
class GlassAlert extends StatelessWidget {
  const GlassAlert({super.key, required this.title, required this.text, required this.action, required this.danger});

  final String title, text, action;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final cancel = _Capsule(label: tr('Annuler'), onTap: () => Navigator.pop(context, false));
    final go = _Capsule(key: const Key('confirm'), label: action, danger: danger, main: !danger, onTap: () => Navigator.pop(context, true));
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
    // Côte à côte si les deux tiennent, sinon l'un sous l'autre, l'action en premier.
    final side = (action.length > tr('Annuler').length ? action.length : tr('Annuler').length) * scale <= 14;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Semantics(
            scopesRoute: true,
            namesRoute: true,
            label: title,
            explicitChildNodes: true,
            child: Glass(
              radius: 34,
              thick: true,
              child: Material(
                type: MaterialType.transparency,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 22, 16, 16),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text(title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: SafeLensColors.ink))),
                    if (text.isNotEmpty)
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                          child: Text(text, style: TextStyle(fontSize: 16, height: 1.4, color: SafeLensColors.ink.withValues(alpha: 0.82))),
                        ),
                      ),
                    const SizedBox(height: 20),
                    if (side) Row(spacing: 10, children: [Expanded(child: cancel), Expanded(child: go)]) else ...[go, const SizedBox(height: 8), cancel],
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bouton en gélule d'une question.
class _Capsule extends StatelessWidget {
  const _Capsule({super.key, required this.label, required this.onTap, this.main = false, this.danger = false});

  final String label;
  final VoidCallback onTap;
  final bool main, danger;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        onTap: onTap,
        excludeSemantics: true,
        child: Pressable(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 50),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: main ? SafeLensColors.action : SafeLensColors.field, borderRadius: BorderRadius.circular(999)),
            child: Text(label,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: main ? Colors.white : (danger ? SafeLensColors.stop : SafeLensColors.ink))),
          ),
        ),
      );
}

typedef Choice<T> = ({T value, String label, IconData? icon});

/// Quelques choix : menu de verre sur iPhone, panneau du bas ailleurs.
/// [from] : le bouton touché ; le menu en sort et y retourne. Sans lui, il monte du bas de l'écran.
Future<T?> chooseAction<T>(BuildContext context, List<Choice<T>> choices, {String? title, BuildContext? from}) {
  if (isIos) {
    final box = from?.findRenderObject(), root = Navigator.of(context).overlay?.context.findRenderObject();
    final anchor = box is RenderBox && box.hasSize && root is RenderBox ? box.localToGlobal(Offset.zero, ancestor: root) & box.size : null;
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: tr('Annuler'),
      barrierColor: glassBarrier,
      transitionDuration: const Duration(milliseconds: 380),
      pageBuilder: (_, __, ___) => GlassMenu<T>(title: title, choices: choices, cancel: anchor == null),
      transitionBuilder: (_, a, __, child) => _MenuPlace(animation: a, anchor: anchor, child: child),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (title != null) Padding(padding: const EdgeInsets.fromLTRB(20, 20, 20, 8), child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
        for (final c in choices)
          ListTile(leading: c.icon == null ? null : AppIcon(c.icon), title: Text(c.label), onTap: () => Navigator.pop(ctx, c.value)),
      ]),
    ),
  );
}

/// Menu : une icône et un texte par choix.
class GlassMenu<T> extends StatelessWidget {
  const GlassMenu({super.key, required this.choices, this.title, this.cancel = false});

  final String? title;
  final List<Choice<T>> choices;
  final bool cancel;

  @override
  Widget build(BuildContext context) {
    Widget row(String label, IconData? icon, VoidCallback onTap, {bool quiet = false}) => InkWell(
          onTap: onTap,
          highlightColor: SafeLensColors.field,
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            child: Row(children: [
              if (icon != null) ...[SizedBox(width: 26, child: AppIcon(icon, size: 21, color: SafeLensColors.ink)), const SizedBox(width: 14)],
              Expanded(child: Text(label, style: TextStyle(fontSize: 17, fontWeight: quiet ? FontWeight.w600 : FontWeight.w500, color: SafeLensColors.ink))),
            ]),
          ),
        );
    return Glass(
      radius: 30,
      thick: true,
      child: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (title != null) Padding(padding: const EdgeInsets.fromLTRB(20, 10, 20, 6), child: Text(title!, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: SafeLensColors.muted))),
            for (final c in choices) row(c.label, c.icon, () => Navigator.pop(context, c.value)),
            if (cancel) ...[
              Padding(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6), child: ColoredBox(color: SafeLensColors.line, child: const SizedBox(height: 0.6))),
              row(tr('Annuler'), null, () => Navigator.pop(context), quiet: true),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Place le menu contre le bouton touché, dessous s'il y a la place, sinon dessus.
class _MenuPlace extends StatelessWidget {
  const _MenuPlace({required this.animation, required this.anchor, required this.child});

  final Animation<double> animation;
  final Rect? anchor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context), safe = MediaQuery.paddingOf(context), a = anchor;
    if (a == null) {
      return Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.fromLTRB(8, safe.top + 20, 8, 8 + safe.bottom * 0.4),
          child: _Emerge(animation: animation, from: Alignment.bottomCenter, child: child),
        ),
      );
    }
    final width = (size.width - 32).clamp(0.0, 280.0);
    final under = size.height - safe.bottom - a.bottom, over = a.top - safe.top;
    final below = under >= 260 || under >= over;
    final left = (a.center.dx > size.width / 2 ? a.right - width : a.left).clamp(16.0, size.width - 16 - width);
    return Stack(children: [
      Positioned(
        left: left,
        width: width,
        top: below ? a.bottom + 8 : null,
        bottom: below ? null : size.height - a.top + 8,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: (below ? under : over) - 16),
          child: _Emerge(
            animation: animation,
            small: 0.3,
            from: Alignment((a.center.dx - left) / width * 2 - 1, below ? -1 : 1),
            child: child,
          ),
        ),
      ),
    ]);
  }
}

/// Feuille de l'iPhone : détachée des bords, au-dessus du clavier, avec une poignée.
class GlassSheet extends StatelessWidget {
  const GlassSheet({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context), keyboard = media.viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(8, 0, 8, 8 + keyboard),
      child: Glass(
        radius: SafeLensRadius.sheet,
        thick: true,
        child: Material(
          type: MaterialType.transparency,
          child: MediaQuery(
            data: media.copyWith(padding: media.padding.copyWith(bottom: keyboard > 0 ? 0 : 6), viewInsets: EdgeInsets.zero),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 36, height: 5, margin: const EdgeInsets.fromLTRB(0, 7, 0, 10), decoration: BoxDecoration(color: SafeLensColors.hint.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(9))),
              Flexible(child: child),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Choix parmi 2 à 4 : contrôle segmenté.
class AppSegmented<T extends Object> extends StatelessWidget {
  const AppSegmented({super.key, required this.segments, required this.value, required this.onChanged});

  final Map<T, String> segments;
  final T? value;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    if (isIos) {
      final keys = segments.keys.toList(), at = value == null ? -1 : keys.indexOf(value!);
      return Opacity(
        opacity: change == null ? 0.5 : 1,
        child: Container(
          height: 40 * (MediaQuery.textScalerOf(context).scale(10) / 10).clamp(1.0, 1.3),
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: SafeLensColors.dark ? const Color(0xFF2C2C2E) : const Color(0xFFE4E4E9), borderRadius: BorderRadius.circular(999)),
          child: LensRow(
            count: keys.length,
            index: at < 0 ? null : at,
            onChanged: change == null ? null : (i) => change(keys[i]),
            lens: DecoratedBox(
              decoration: BoxDecoration(
                color: SafeLensColors.dark ? const Color(0xFF636366) : Colors.white,
                borderRadius: BorderRadius.circular(999),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 8, offset: const Offset(0, 2))],
              ),
            ),
            builder: (_, i, near) => Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(segments[keys[i]]!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, fontWeight: near > 0.5 ? FontWeight.w600 : FontWeight.w500, color: SafeLensColors.ink)),
              ),
            ),
          ),
        ),
      );
    }
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<T>(
        showSelectedIcon: false,
        emptySelectionAllowed: value == null,
        segments: [for (final e in segments.entries) ButtonSegment(value: e.key, label: Text(e.value))],
        selected: {if (value != null) value!},
        onSelectionChanged: change == null ? null : (s) => s.isEmpty ? null : change(s.first),
      ),
    );
  }
}

/// Liste déroulante : roue d'Apple sur iPhone, menu Material ailleurs.
class AppSelect<T extends Object> extends StatelessWidget {
  const AppSelect({super.key, required this.label, required this.value, required this.options, required this.onChanged, this.hint, this.validator});

  final String label;
  final T? value;
  final List<Choice<T>> options;
  final ValueChanged<T> onChanged;
  final String? hint;
  final FormFieldValidator<T>? validator;

  @override
  Widget build(BuildContext context) {
    if (!isIos) {
      return DropdownButtonFormField<T>(
        initialValue: value,
        isExpanded: true,
        borderRadius: BorderRadius.circular(18),
        decoration: InputDecoration(labelText: label, hintText: hint),
        validator: validator,
        items: [
          for (final o in options)
            DropdownMenuItem(
              value: o.value,
              child: Row(children: [
                if (o.icon != null) ...[AppIcon(o.icon, size: 20), const SizedBox(width: 10)],
                Flexible(child: Text(o.label, overflow: TextOverflow.ellipsis)),
              ]),
            ),
        ],
        onChanged: (v) => v == null ? null : onChanged(v),
      );
    }
    final current = options.where((o) => o.value == value).firstOrNull;
    return FormField<T>(
      key: ValueKey(value),
      initialValue: value,
      validator: validator,
      builder: (field) => Semantics(
        button: true,
        label: label,
        value: current?.label ?? hint,
        excludeSemantics: true,
        onTap: () => _wheel(context),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _wheel(context),
          child: InputDecorator(
            isEmpty: current == null && hint == null,
            decoration: InputDecoration(labelText: label, errorText: field.errorText, suffixIcon: Icon(CupertinoIcons.chevron_up_chevron_down, size: 17, color: SafeLensColors.muted)),
            child: Row(children: [
              if (current?.icon != null) ...[AppIcon(current!.icon, size: 20, color: SafeLensColors.accent), const SizedBox(width: 10)],
              Flexible(
                child: Text(current?.label ?? hint ?? '',
                    overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, color: current == null ? SafeLensColors.hint : SafeLensColors.ink)),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _wheel(BuildContext context) async {
    FocusManager.instance.primaryFocus?.unfocus();
    var picked = options.indexWhere((o) => o.value == value).clamp(0, options.length - 1);
    final ok = await showPickerPanel(
      context,
      CupertinoPicker(
        itemExtent: 38,
        magnification: 1.1,
        useMagnifier: true,
        scrollController: FixedExtentScrollController(initialItem: picked),
        onSelectedItemChanged: (i) => picked = i,
        children: [for (final o in options) Center(child: Text(o.label, style: TextStyle(fontSize: 19, color: SafeLensColors.ink)))],
      ),
    );
    if (ok) onChanged(options[picked].value);
  }
}

/// Panneau du bas avec une roue d'Apple ; vrai si l'utilisateur valide.
Future<bool> showPickerPanel(BuildContext context, Widget picker) async =>
    await showModalBottomSheet<bool>(
      context: context,
      elevation: 0,
      backgroundColor: Colors.transparent,
      barrierColor: glassBarrier,
      isScrollControlled: true,
      enableDrag: false, // glisser fait tourner la roue
      builder: (ctx) => GlassSheet(
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                DiscButton(icon: Icons.close_rounded, label: tr('Annuler'), onTap: () => Navigator.pop(ctx, false)),
                DiscButton(key: const Key('picker-ok'), icon: Icons.check_rounded, label: tr('Valider'), main: true, onTap: () => Navigator.pop(ctx, true)),
              ]),
            ),
            SizedBox(height: 216, child: picker),
          ]),
        ),
      ),
    ) ??
    false;

/// Bouton rond posé sur une feuille de verre : plein, car deux verres l'un sur l'autre se brouillent.
class DiscButton extends StatelessWidget {
  const DiscButton({super.key, required this.icon, required this.label, required this.onTap, this.main = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool main;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        onTap: onTap,
        excludeSemantics: true,
        child: Pressable(
          onTap: onTap,
          scale: 0.92,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: main ? SafeLensColors.action : SafeLensColors.field, shape: BoxShape.circle),
            child: AppIcon(icon, size: 20, color: main ? Colors.white : SafeLensColors.ink),
          ),
        ),
      );
}

/// Date et heure : une seule roue sur iPhone, calendrier puis horloge ailleurs.
Future<DateTime?> pickDateTime(BuildContext context, {required DateTime initial, required DateTime first, required DateTime last}) async {
  final start = initial.isBefore(first) ? first : initial;
  if (isIos) {
    var picked = start;
    final ok = await showPickerPanel(
      context,
      CupertinoDatePicker(initialDateTime: start, minimumDate: first, maximumDate: last, use24hFormat: true, onDateTimeChanged: (d) => picked = d),
    );
    return ok ? picked : null;
  }
  final day = await showDatePicker(context: context, initialDate: start, firstDate: first, lastDate: last);
  if (day == null || !context.mounted) return null;
  final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(start));
  return time == null ? null : DateTime(day.year, day.month, day.day, time.hour, time.minute);
}

/// Attente : roue d'Apple ou cercle Material.
class Spinner extends StatelessWidget {
  const Spinner({super.key, this.size = 20, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: isIos ? CupertinoActivityIndicator(radius: size / 2, color: color) : CircularProgressIndicator(strokeWidth: size < 24 ? 2.5 : 4, color: color),
      );
}
