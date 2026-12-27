import 'package:flutter/material.dart';
import '../../core/icons.dart';

import '../../core/forms.dart';
import '../../core/i18n.dart';
import '../../core/sheets.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'ppe.dart';

/// Servir une demande : taille et quantité ajustables, ou pièce à choisir par son numéro.
Future<PpeIssue?> askGive(BuildContext context, {required PpeIssue request, required PpeOverview overview, required PpeRepository repository}) =>
    openSheet<PpeIssue>(context, _GiveSheet(request: request, overview: overview, repository: repository));

class _GiveSheet extends StatefulWidget {
  const _GiveSheet({required this.request, required this.overview, required this.repository});

  final PpeIssue request;
  final PpeOverview overview;
  final PpeRepository repository;

  @override
  State<_GiveSheet> createState() => _GiveSheetState();
}

class _GiveSheetState extends State<_GiveSheet> with FormRunner {
  late String _size = widget.request.size;
  late int _quantity = widget.request.quantity;
  String? _unitId;

  static const _tracked = {'harness', 'gas_detector', 'scba'};

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    final o = widget.overview;
    final tracked = _tracked.contains(r.item);
    final units = o.units.where((u) => u.item == r.item && u.siteId == r.siteId && u.usable).toList();
    // Seules les tailles présentes au magasin, et celle qui a été demandée.
    final sizes = r.size.isEmpty ? const <String>[] : ({r.size, for (final s in o.stock) if (s.siteId == r.siteId && s.item == r.item && s.quantity > 0) s.size}.toList()..sort(_bySize));
    final left = o.inStock(r.siteId, r.item, _size);
    final ready = tracked ? _unitId != null : _quantity <= left;
    return SheetBody(title: tr('Remettre à {0}', [r.holderName]), hint: [r.name, if (r.note.isNotEmpty) '« ${r.note} »'].join(' · '), children: [
      if (tracked && units.isEmpty)
        Text(tr('Aucune pièce contrôlée disponible sur ce site.'), style: const TextStyle(fontWeight: FontWeight.w700))
      else if (tracked)
        for (final u in units)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ChoiceTile(
              key: Key('pick-${u.id}'),
              icon: ppeIcon(u.item),
              label: tr('n° {0}', [u.serial]),
              color: SafeLensColors.teal,
              selected: _unitId == u.id,
              onTap: () => setState(() => _unitId = u.id),
            ),
          )
      else ...[
        if (sizes.length > 1) ...[
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final s in sizes)
              ChoiceChip(key: Key('size-$s'), label: Text('$s (${o.inStock(r.siteId, r.item, s)})'), selected: s == _size, onSelected: (_) => setState(() => _size = s)),
          ]),
          const SizedBox(height: 12),
        ],
        PpeStepper(value: _quantity, max: 50, onChanged: (v) => setState(() => _quantity = v)),
        const SizedBox(height: 6),
        Text(tr('{0} en stock', [left]),
            style: TextStyle(fontWeight: FontWeight.w700, color: _quantity > left ? SafeLensColors.readable(SafeLensColors.red) : SafeLensColors.muted)),
      ],
      FormError(error),
      const SizedBox(height: 16),
      GradientButton(
        key: const Key('sheet-send'),
        label: tr('Remettre'),
        busy: busy,
        onPressed: ready
            ? () => run(() async {
                  final done = await widget.repository.give(r.id, size: tracked ? null : _size, quantity: tracked ? null : _quantity, unitId: _unitId);
                  if (context.mounted) Navigator.pop(context, done);
                })
            : null,
      ),
    ]);
  }
}

const _letters = ['S', 'M', 'L', 'XL', 'XXL'];
int _bySize(String a, String b) => (int.tryParse(a) ?? _letters.indexOf(a)).compareTo(int.tryParse(b) ?? _letters.indexOf(b));

/// Quantité : moins, plus.
class PpeStepper extends StatelessWidget {
  const PpeStepper({super.key, required this.value, required this.max, required this.onChanged});

  final int value;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(child: Text(tr('Quantité'), style: const TextStyle(fontWeight: FontWeight.w700))),
        IconButton.filledTonal(key: const Key('less'), tooltip: tr('Moins'), onPressed: value > 1 ? () => onChanged(value - 1) : null, icon: const AppIcon(Icons.remove_rounded)),
        SizedBox(width: 48, child: Text('$value', key: const Key('quantity'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
        IconButton.filledTonal(key: const Key('more'), tooltip: tr('Plus'), onPressed: value < max ? () => onChanged(value + 1) : null, icon: const AppIcon(Icons.add_rounded)),
      ]);
}

/// Contrôle périodique : bon pour le service, ou hors service avec le défaut.
Future<PpeUnit?> askCheck(BuildContext context, PpeUnit unit, PpeRepository repository) => openSheet<PpeUnit>(context, _CheckSheet(unit: unit, repository: repository));

class _CheckSheet extends StatefulWidget {
  const _CheckSheet({required this.unit, required this.repository});

  final PpeUnit unit;
  final PpeRepository repository;

  @override
  State<_CheckSheet> createState() => _CheckSheetState();
}

class _CheckSheetState extends State<_CheckSheet> with FormRunner {
  final _text = TextEditingController();
  bool? _ok;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.unit;
    final ready = _ok == true || (_ok == false && _text.text.trim().length >= 3);
    Widget choice(bool v, IconData icon, String label, Color color) => Expanded(
          child: ChoiceTile(key: Key('check-$v'), icon: icon, label: label, color: color, selected: _ok == v, onTap: () => setState(() => _ok = v)),
        );
    return SheetBody(title: ppeName(u.item, serial: u.serial), hint: tr('Contrôle à faire par une personne compétente, pièce en main.'), children: [
      Row(children: [
        choice(true, Icons.verified_rounded, tr('Bon pour le service'), SafeLensColors.teal),
        const SizedBox(width: 10),
        choice(false, Icons.block_rounded, tr('Hors service'), SafeLensColors.red),
      ]),
      if (_ok != null) ...[
        const SizedBox(height: 14),
        TextField(
          key: const Key('sheet-text'),
          controller: _text,
          minLines: 2,
          maxLines: 3,
          maxLength: 300,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: _ok! ? '${tr('Remarque')} (${tr('facultatif')})' : tr('Quel défaut ?'), counterText: '', alignLabelWithHint: true),
        ),
      ],
      if (_ok == false && u.holderName != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(tr('{0} porte cet équipement : allez le voir tout de suite.', [u.holderName]),
              style: TextStyle(fontWeight: FontWeight.w700, height: 1.35, color: SafeLensColors.readable(SafeLensColors.red))),
        ),
      FormError(error),
      const SizedBox(height: 16),
      GradientButton(
        key: const Key('sheet-send'),
        label: tr('Enregistrer le contrôle'),
        busy: busy,
        onPressed: ready
            ? () => run(() async {
                  final done = await widget.repository.check(u.id, ok: _ok!, comment: _text.text.trim());
                  if (context.mounted) Navigator.pop(context, done);
                })
            : null,
        gradient: _ok == false ? stopGradient : SafeLensGradients.brand,
        glow: _ok == false ? SafeLensColors.red : SafeLensColors.orange,
      ),
    ]);
  }
}
