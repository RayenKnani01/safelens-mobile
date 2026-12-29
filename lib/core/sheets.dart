import 'package:flutter/material.dart';
import 'icons.dart';

import 'adaptive.dart';
import 'forms.dart';
import 'i18n.dart';
import 'theme.dart';
import 'ui.dart';

/// Panneau du bas : titre, contenu, bouton. Il reste ouvert si le serveur refuse, avec la raison.
Future<T?> openSheet<T>(BuildContext context, Widget child) => showAppSheet<T>(context, (_) => child);

/// Panneau du bas. Sur l'iPhone, une feuille de verre détachée des bords, dont l'arrondi suit celui de l'écran.
Future<T?> showAppSheet<T>(BuildContext context, WidgetBuilder builder) {
  if (!isIos) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: SafeLensColors.sheet,
      builder: (ctx) => Padding(padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom), child: builder(ctx)),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    elevation: 0,
    backgroundColor: Colors.transparent,
    barrierColor: glassBarrier,
    builder: (ctx) => GlassSheet(child: Builder(builder: builder)),
  );
}

class SheetBody extends StatelessWidget {
  const SheetBody({super.key, required this.title, this.hint, required this.children});

  final String title;
  final String? hint;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, isIos ? 6 : 20, 20, 20),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            if (hint != null) ...[
              const SizedBox(height: 6),
              Text(hint!, style: TextStyle(color: SafeLensColors.muted, height: 1.4)),
            ],
            const SizedBox(height: 16),
            ...children,
          ]),
        ),
      );
}

InputBorder get redBorder => fieldBorder(SafeLensColors.red, 2);
const stopGradient = LinearGradient(colors: [Color(0xFFD92D45), Color(0xFFB4162F)]);

/// Une décision avec un texte : signer, refuser, arrêter, reprendre, annuler.
Future<T?> askText<T>(
  BuildContext context, {
  required String title,
  required String action,
  required String label,
  required Future<T> Function(String text) onSend,
  String? hint,
  bool required = false,
  bool danger = false,
  List<String> quick = const [],
  Widget? before,
}) =>
    openSheet<T>(context, _TextSheet<T>(title: title, action: action, label: label, onSend: onSend, hint: hint, required: required, danger: danger, quick: quick, before: before));

class _TextSheet<T> extends StatefulWidget {
  const _TextSheet({
    required this.title,
    required this.action,
    required this.label,
    required this.onSend,
    required this.hint,
    required this.required,
    required this.danger,
    required this.quick,
    required this.before,
  });

  final String title, action, label;
  final String? hint;
  final Future<T> Function(String text) onSend;
  final bool required, danger;

  /// Raisons fréquentes, en un seul appui : sur le terrain, écrire prend du temps.
  final List<String> quick;
  final Widget? before;

  @override
  State<_TextSheet<T>> createState() => _TextSheetState<T>();
}

class _TextSheetState<T> extends State<_TextSheet<T>> with FormRunner {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() => run(() async {
        final p = await widget.onSend(_text.text.trim());
        if (mounted) Navigator.pop(context, p);
      });

  @override
  Widget build(BuildContext context) {
    final ready = !widget.required || _text.text.trim().length >= 3;
    return SheetBody(title: widget.title, hint: widget.hint, children: [
      if (widget.before != null) ...[widget.before!, const SizedBox(height: 14)],
      if (widget.quick.isNotEmpty) ...[
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final q in widget.quick)
            ChoiceChip(
              key: Key('quick-$q'),
              label: Text(tr(q)),
              selected: _text.text == tr(q),
              onSelected: (_) => setState(() => _text.text = tr(q)),
            ),
        ]),
        const SizedBox(height: 12),
      ],
      TextField(
        key: const Key('sheet-text'),
        controller: _text,
        maxLines: 3,
        minLines: 2,
        maxLength: 500,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(labelText: widget.required ? widget.label : '${widget.label} (${tr('facultatif')})', counterText: '', alignLabelWithHint: true),
      ),
      FormError(error),
      const SizedBox(height: 16),
      GradientButton(
        key: const Key('sheet-send'),
        label: widget.action,
        busy: busy,
        onPressed: ready ? _send : null,
        gradient: widget.danger ? stopGradient : SafeLensGradients.brand,
        glow: widget.danger ? SafeLensColors.red : SafeLensColors.orange,
      ),
    ]);
  }
}

/// Réponse à choisir : grande zone tactile, couleur une fois choisie.
class ChoiceTile extends StatelessWidget {
  const ChoiceTile({super.key, required this.icon, required this.label, required this.color, required this.selected, required this.onTap});

  final IconData icon;
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: Pressable(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              color: selected ? color.withValues(alpha: SafeLensColors.dark ? 0.24 : 0.14) : SafeLensColors.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: selected ? color : SafeLensColors.line, width: selected ? 2 : 1.4),
            ),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              AppIcon(icon, color: selected ? color : SafeLensColors.muted, size: 22),
              const SizedBox(width: 8),
              Flexible(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700))),
            ]),
          ),
        ),
      );
}
