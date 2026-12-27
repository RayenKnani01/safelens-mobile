import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../auth/auth_widgets.dart';
import 'permit.dart';

typedef PermitAction<T> = Future<Permit> Function(T value);

/// Panneau du bas : titre, contenu, bouton. Il reste ouvert si le serveur refuse, avec la raison.
Future<Permit?> _sheet(BuildContext context, Widget child) => showModalBottomSheet<Permit>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: SafeLensColors.background,
      builder: (ctx) => Padding(padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom), child: child),
    );

class _SheetBody extends StatelessWidget {
  const _SheetBody({required this.title, this.hint, required this.children});

  final String title;
  final String? hint;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            if (hint != null) ...[
              const SizedBox(height: 6),
              Text(hint!, style: const TextStyle(color: SafeLensColors.muted, height: 1.4)),
            ],
            const SizedBox(height: 16),
            ...children,
          ]),
        ),
      );
}

final _redBorder = OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: SafeLensColors.red, width: 2));
const _stopGradient = LinearGradient(colors: [Color(0xFFD92D45), Color(0xFFB4162F)]);

/// Une décision avec un texte : signer, refuser, arrêter, reprendre, annuler.
Future<Permit?> askText(
  BuildContext context, {
  required String title,
  required String action,
  required String label,
  required PermitAction<String> onSend,
  String? hint,
  bool required = false,
  bool danger = false,
  List<String> quick = const [],
  Widget? before,
}) =>
    _sheet(context, _TextSheet(title: title, action: action, label: label, onSend: onSend, hint: hint, required: required, danger: danger, quick: quick, before: before));

class _TextSheet extends StatefulWidget {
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
  final PermitAction<String> onSend;
  final bool required, danger;

  /// Raisons fréquentes, en un seul appui : sur le terrain, écrire prend du temps.
  final List<String> quick;
  final Widget? before;

  @override
  State<_TextSheet> createState() => _TextSheetState();
}

class _TextSheetState extends State<_TextSheet> with FormRunner {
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
    return _SheetBody(title: widget.title, hint: widget.hint, children: [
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
        gradient: widget.danger ? _stopGradient : SafeLensGradients.brand,
        glow: widget.danger ? SafeLensColors.red : SafeLensColors.orange,
      ),
    ]);
  }
}

/// Mesure de gaz : recopier l'écran du détecteur, avec la limite sous chaque case.
Future<Permit?> askGas(BuildContext context, Permit permit, PermitAction<Map<Gas, double>> onSend) =>
    _sheet(context, _GasSheet(permit: permit, onSend: onSend));

class _GasSheet extends StatefulWidget {
  const _GasSheet({required this.permit, required this.onSend});

  final Permit permit;
  final PermitAction<Map<Gas, double>> onSend;

  @override
  State<_GasSheet> createState() => _GasSheetState();
}

class _GasSheetState extends State<_GasSheet> with FormRunner {
  final _fields = {for (final g in Gas.values) g: TextEditingController()};

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  bool _valid(Gas g, double? v) => v != null && v >= 0 && v <= (g == Gas.o2 || g == Gas.lel ? 100 : 100000);

  @override
  Widget build(BuildContext context) {
    final limits = widget.permit.gasLimits;
    final values = {for (final g in Gas.values) g: parseNumber(_fields[g]!.text)};
    final ready = Gas.values.every((g) => _valid(g, values[g]));
    final bad = Gas.values.any((g) => values[g] != null && !limits.ok(g, values[g]!));
    Widget field(Gas g) {
      final v = values[g];
      final out = v != null && !limits.ok(g, v);
      return TextField(
        key: Key('gas-${g.name}'),
        controller: _fields[g],
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textDirection: TextDirection.ltr,
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: out ? SafeLensColors.readable(SafeLensColors.red) : SafeLensColors.ink),
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: g.label,
          suffixText: g.unit,
          suffixStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: SafeLensColors.muted),
          helperText: '${limits.text(g)} ${g.unit}',
          helperMaxLines: 2,
          fillColor: out ? SafeLensColors.softRed : null,
          enabledBorder: out ? _redBorder : null,
          focusedBorder: out ? _redBorder : null,
        ),
      );
    }

    return _SheetBody(title: tr('Mesure de gaz'), hint: tr('Recopiez l’écran du détecteur, à l’endroit exact du travail.'), children: [
      for (final g in Gas.values) ...[field(g), const SizedBox(height: 12)],
      if (bad)
        _Warning(widget.permit.status == PermitStatus.active
            ? tr('Hors limites. Faites sortir l’équipe maintenant : le travail sera arrêté et le HSE prévenu.')
            : tr('Hors limites. Personne n’entre dans la zone ; le HSE sera prévenu.')),
      FormError(error),
      const SizedBox(height: 12),
      GradientButton(
        key: const Key('sheet-send'),
        label: tr('Enregistrer la mesure'),
        busy: busy,
        onPressed: ready
            ? () => run(() async {
                  final p = await widget.onSend({for (final e in values.entries) e.key: e.value!});
                  if (bad) HapticFeedback.heavyImpact();
                  if (context.mounted) Navigator.pop(context, p);
                })
            : null,
        gradient: bad ? _stopGradient : SafeLensGradients.brand,
        glow: bad ? SafeLensColors.red : SafeLensColors.orange,
      ),
    ]);
  }
}

class _Warning extends StatelessWidget {
  const _Warning(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Container(
          key: const Key('gas-warning'),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: SafeLensColors.softRed, borderRadius: BorderRadius.circular(16)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.warning_amber_rounded, color: SafeLensColors.red),
            const SizedBox(width: 10),
            Expanded(
              child: Text(text, style: TextStyle(color: SafeLensColors.readable(SafeLensColors.red, on: SafeLensColors.softRed), fontWeight: FontWeight.w700, height: 1.35)),
            ),
          ]),
        ),
      );
}

/// Vérification de la zone par le superviseur : en ordre, ou à reprendre avec une explication.
Future<Permit?> askClose(BuildContext context, Permit permit, Future<Permit> Function(bool accepted, String comment) onSend) =>
    _sheet(context, _CloseSheet(permit: permit, onSend: onSend));

class _CloseSheet extends StatefulWidget {
  const _CloseSheet({required this.permit, required this.onSend});

  final Permit permit;
  final Future<Permit> Function(bool accepted, String comment) onSend;

  @override
  State<_CloseSheet> createState() => _CloseSheetState();
}

class _CloseSheetState extends State<_CloseSheet> with FormRunner {
  final _text = TextEditingController();
  bool? _ok;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ready = _ok == true || (_ok == false && _text.text.trim().length >= 3);
    Widget choice(bool v, IconData icon, String label, Color color) => Expanded(
          child: _Choice(key: Key('close-$v'), icon: icon, label: label, color: color, selected: _ok == v, onTap: () => setState(() => _ok = v)),
        );
    return _SheetBody(
      title: tr('Vérifier la zone'),
      hint: tr('Allez voir sur place avant de répondre : {0}.', [widget.permit.place]),
      children: [
        Row(children: [
          choice(true, Icons.check_circle_rounded, tr('Zone en ordre'), SafeLensColors.teal),
          const SizedBox(width: 10),
          choice(false, Icons.replay_rounded, tr('À reprendre'), SafeLensColors.red),
        ]),
        const SizedBox(height: 14),
        if (_ok != null)
          TextField(
            key: const Key('sheet-text'),
            controller: _text,
            minLines: 2,
            maxLines: 3,
            maxLength: 500,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: _ok! ? '${tr('Remarque')} (${tr('facultatif')})' : tr('Ce qui reste à faire'), counterText: '', alignLabelWithHint: true),
          ),
        FormError(error),
        const SizedBox(height: 16),
        GradientButton(
          key: const Key('sheet-send'),
          label: _ok == false ? tr('Renvoyer au responsable') : tr('Clore le permis'),
          busy: busy,
          onPressed: ready
              ? () => run(() async {
                    final p = await widget.onSend(_ok!, _text.text.trim());
                    if (context.mounted) Navigator.pop(context, p);
                  })
              : null,
        ),
      ],
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({super.key, required this.icon, required this.label, required this.color, required this.selected, required this.onTap});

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
              color: selected ? color.withValues(alpha: 0.14) : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: selected ? color : SafeLensColors.line, width: selected ? 2 : 1.4),
            ),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, color: selected ? color : SafeLensColors.muted, size: 22),
              const SizedBox(width: 8),
              Flexible(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700))),
            ]),
          ),
        ),
      );
}

/// Précautions à confirmer une par une, sur place : avant de commencer, ou en rendant la zone.
class PermitChecksScreen extends StatefulWidget {
  const PermitChecksScreen({super.key, required this.title, required this.intro, required this.items, required this.action, required this.onSend});

  final String title, intro, action;
  final List<Check> items;
  final PermitAction<CheckAnswers> onSend;

  @override
  State<PermitChecksScreen> createState() => _PermitChecksScreenState();
}

class _PermitChecksScreenState extends State<PermitChecksScreen> with FormRunner {
  final Map<String, bool> _done = {};
  late final _comments = {for (final c in widget.items) c.key: TextEditingController()};

  @override
  void dispose() {
    for (final c in _comments.values) {
      c.dispose();
    }
    super.dispose();
  }

  int get _answered => widget.items.where((c) => _done[c.key] == true || (_done[c.key] == false && _comments[c.key]!.text.trim().length >= 3)).length;

  Future<void> _send() => run(() async {
        final p = await widget.onSend({for (final c in widget.items) c.key: (done: _done[c.key]!, comment: _done[c.key]! ? '' : _comments[c.key]!.text.trim())});
        if (mounted) Navigator.pop(context, p);
      });

  @override
  Widget build(BuildContext context) {
    final n = widget.items.length;
    final left = n - _answered;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        Text(widget.intro, style: const TextStyle(color: SafeLensColors.muted, height: 1.4)),
        const SizedBox(height: 12),
        LinearProgressIndicator(value: _answered / n, minHeight: 8, borderRadius: BorderRadius.circular(8), color: SafeLensColors.teal, backgroundColor: SafeLensColors.line),
        const SizedBox(height: 14),
        for (final c in widget.items)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: AppCard(
              key: Key('check-${c.key}'),
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(c.text, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5, height: 1.3)),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: _Choice(
                      key: Key('done-${c.key}'),
                      icon: Icons.check_circle_rounded,
                      label: tr('Fait'),
                      color: SafeLensColors.teal,
                      selected: _done[c.key] == true,
                      onTap: () => setState(() => _done[c.key] = true),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: c.critical
                        ? Text(tr('Obligatoire'), textAlign: TextAlign.center, style: const TextStyle(color: SafeLensColors.muted, fontWeight: FontWeight.w600))
                        : _Choice(
                            key: Key('na-${c.key}'),
                            icon: Icons.remove_circle_outline_rounded,
                            label: tr('Sans objet'),
                            color: SafeLensColors.violet,
                            selected: _done[c.key] == false,
                            onTap: () => setState(() => _done[c.key] = false),
                          ),
                  ),
                ]),
                if (_done[c.key] == false) ...[
                  const SizedBox(height: 10),
                  TextField(
                    key: Key('why-${c.key}'),
                    controller: _comments[c.key],
                    maxLength: 300,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(labelText: tr('Pourquoi ?'), counterText: ''),
                  ),
                ],
              ]),
            ),
          ),
        FormError(error),
      ]),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 14),
        child: GradientButton(
          key: const Key('checks-send'),
          label: left == 0 ? widget.action : tr('Encore {0} à confirmer', [left]),
          busy: busy,
          onPressed: left == 0 ? _send : null,
        ),
      ),
    );
  }
}
