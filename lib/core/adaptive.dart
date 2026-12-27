import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'i18n.dart';
import 'icons.dart';
import 'theme.dart';

/// Commandes qui prennent la forme de la plateforme : Apple sur iPhone, Material ailleurs.

/// Page suivante. [modal] : tâche à part (nouveau signalement), qui monte du bas sur iPhone.
Route<T> appRoute<T>(WidgetBuilder builder, {bool modal = false}) =>
    isIos ? CupertinoPageRoute<T>(builder: builder, fullscreenDialog: modal) : MaterialPageRoute<T>(builder: builder, fullscreenDialog: modal);

/// Question avec Annuler et une action.
Future<bool> confirmDialog(BuildContext context, {required String title, required String text, required String action, bool danger = false}) async {
  final ok = await showAdaptiveDialog<bool>(
    context: context,
    builder: (ctx) => isIos
        ? CupertinoAlertDialog(
            title: Text(title),
            content: Padding(padding: const EdgeInsets.only(top: 4), child: Text(text)),
            actions: [
              CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Annuler'))),
              CupertinoDialogAction(
                key: const Key('confirm'),
                isDefaultAction: !danger,
                isDestructiveAction: danger,
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(action),
              ),
            ],
          )
        : AlertDialog(
            title: Text(title),
            content: Text(text),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Annuler'))),
              TextButton(key: const Key('confirm'), onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
            ],
          ),
  );
  return ok ?? false;
}

typedef Choice<T> = ({T value, String label, IconData? icon});

/// Quelques choix : feuille d'actions sur iPhone, panneau du bas ailleurs.
Future<T?> chooseAction<T>(BuildContext context, List<Choice<T>> choices, {String? title}) {
  if (isIos) {
    return showCupertinoModalPopup<T>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: title == null ? null : Text(title),
        actions: [
          for (final c in choices) CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx, c.value), child: Text(c.label)),
        ],
        cancelButton: CupertinoActionSheetAction(isDefaultAction: true, onPressed: () => Navigator.pop(ctx), child: Text(tr('Annuler'))),
      ),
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
      return SizedBox(
        width: double.infinity,
        child: CupertinoSlidingSegmentedControl<T>(
          groupValue: value,
          backgroundColor: SafeLensColors.dark ? const Color(0xFF2C2C2E) : const Color(0xFFE4E4E9),
          thumbColor: SafeLensColors.dark ? const Color(0xFF636366) : Colors.white,
          disabledChildren: change == null ? segments.keys.toSet() : const {},
          onValueChanged: (v) {
            if (v == null || change == null) return;
            HapticFeedback.selectionClick();
            change(v);
          },
          children: {
            for (final e in segments.entries)
              e.key: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
                child: Text(e.value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13.5, fontWeight: e.key == value ? FontWeight.w600 : FontWeight.w500, color: SafeLensColors.ink)),
              ),
          },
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
    await showCupertinoModalPopup<bool>(
      context: context,
      builder: (ctx) => Material(
        color: SafeLensColors.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                CupertinoButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Annuler'))),
                CupertinoButton(
                    key: const Key('picker-ok'), onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Valider'), style: const TextStyle(fontWeight: FontWeight.w600))),
              ]),
            ),
            SizedBox(height: 220, child: picker),
          ]),
        ),
      ),
    ) ??
    false;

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
