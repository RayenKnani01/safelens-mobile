import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../../core/adaptive.dart';
import '../../core/icons.dart';

import '../../core/forms.dart';
import '../../core/i18n.dart';
import '../../core/motion.dart';
import '../../core/success.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../sites/site.dart';
import '../sites/site_picker_screen.dart';
import 'ppe.dart';
import 'ppe_sheets.dart';

/// Demander un EPI, ou remplacer celui qu'on a ([replaces]).
class PpeRequestScreen extends StatefulWidget {
  const PpeRequestScreen({super.key, required this.repository, required this.sites, this.mySites = const {}, this.replaces, this.showMap = true});

  final PpeRepository repository;
  final SitesRepository sites;
  final Set<String> mySites;
  final PpeIssue? replaces;
  final bool showMap;

  @override
  State<PpeRequestScreen> createState() => _PpeRequestScreenState();
}

class _PpeRequestScreenState extends State<PpeRequestScreen> with FormRunner {
  final _uuid = const Uuid().v4();
  final _note = TextEditingController();
  List<PpeItem>? _items;
  String? _loadError;
  PpeItem? _item;
  late String _size = widget.replaces?.size ?? '';
  late int _quantity = widget.replaces?.quantity ?? 1;
  late String? _reason = widget.replaces == null ? 'new' : null;
  Site? _site;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final items = await widget.repository.catalog();
      final sites = await widget.sites.list().catchError((_) => <Site>[]);
      if (!mounted) return;
      setState(() {
        _items = items;
        _item = items.where((i) => i.key == widget.replaces?.item).firstOrNull;
        _site = widget.replaces == null ? siteToSuggest(sites, widget.mySites) : sites.where((s) => s.id == widget.replaces!.siteId).firstOrNull;
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = errorText(e));
    }
  }

  Future<void> _pickSite() async {
    final s = await Navigator.push<Site>(
      context,
      appRoute<Site>((_) => SitePickerScreen(repository: widget.sites, selectedId: _site?.id, mine: widget.mySites, showMap: widget.showMap)),
    );
    if (s != null && mounted) setState(() => _site = s);
  }

  Future<void> _send() async {
    final ok = await run(() => widget.repository.request({
          'siteId': _site!.id,
          'item': _item!.key,
          if (_size.isNotEmpty) 'size': _size,
          if (!_item!.tracked) 'quantity': _quantity,
          'reason': _reason,
          if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
          if (widget.replaces != null) 'replacesId': widget.replaces!.id,
          'clientUuid': _uuid,
        }));
    if (!ok || !mounted) return;
    await showSuccess(context, title: tr('Demande envoyée'), subtitle: tr('Le superviseur est prévenu.'));
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final item = _item;
    final ready = item != null && _site != null && _reason != null && (item.sizes.isEmpty || _size.isNotEmpty);
    return Scaffold(
      appBar: TopBar(title: widget.replaces == null ? tr('Demander un EPI') : tr('Remplacer un EPI')),
      body: items == null
          ? (_loadError == null
              ? const SkeletonList(count: 5)
              : EmptyState(icon: Icons.wifi_off_rounded, text: _loadError!, photo: Photos.platform, action: tr('Réessayer'), onAction: _load))
          : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
              if (widget.replaces != null)
                AppCard(
                  child: Row(children: [
                    SoftIcon(ppeIcon(widget.replaces!.item), color: SafeLensColors.orange, background: SafeLensColors.softOrange, size: 24),
                    const SizedBox(width: 12),
                    Expanded(child: Text(widget.replaces!.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
                  ]),
                )
              else
                _Grid(items: items, selected: item?.key, onPick: (i) => setState(() {
                      _item = i;
                      _size = '';
                      if (i.tracked) _quantity = 1;
                    })),
              if (item != null) ...[
                if (item.sizes.isNotEmpty) ...[
                  _title(tr('Taille')),
                  Wrap(spacing: 8, runSpacing: 4, children: [
                    for (final s in item.sizes)
                      ChoiceChip(
                        key: Key('size-$s'),
                        label: Padding(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4), child: Text(s, style: const TextStyle(fontSize: 15))),
                        selected: s == _size,
                        onSelected: (_) => setState(() => _size = s),
                      ),
                  ]),
                ],
                if (!item.tracked) ...[const SizedBox(height: 16), PpeStepper(value: _quantity, max: 50, onChanged: (v) => setState(() => _quantity = v))],
                _title(tr('Pourquoi ?')),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final r in [if (widget.replaces == null) 'new', 'worn', 'lost', 'size'])
                    ChoiceChip(key: Key('reason-$r'), label: Text(reasonLabel(r)), selected: r == _reason, onSelected: (_) => setState(() => _reason = r)),
                ]),
                const SizedBox(height: 14),
                TextField(
                  key: const Key('note'),
                  controller: _note,
                  maxLength: 300,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(labelText: '${tr('Précision')} (${tr('facultatif')})', counterText: ''),
                ),
                const SizedBox(height: 14),
                AppCard(
                  key: const Key('pick-site'),
                  onTap: _pickSite,
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    SoftIcon(_site?.kind.icon ?? Icons.map_rounded, color: _site?.kind.color ?? SafeLensColors.petrol, background: (_site?.kind.color ?? SafeLensColors.petrol).withValues(alpha: 0.12), size: 22),
                    const SizedBox(width: 12),
                    Expanded(child: Text(_site?.name ?? tr('Choisir le site'), style: const TextStyle(fontWeight: FontWeight.w700))),
                    AppIcon(Icons.chevron_right_rounded, color: SafeLensColors.muted),
                  ]),
                ),
              ],
              FormError(error),
            ]),
      bottomNavigationBar: item == null
          ? null
          : BottomActions(child: SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: GradientButton(key: const Key('send-request'), label: tr('Envoyer la demande'), icon: Icons.send_rounded, busy: busy, onPressed: ready ? _send : null),
            )),
    );
  }

  Widget _title(String text) => Padding(padding: const EdgeInsets.fromLTRB(2, 18, 2, 10), child: SectionTitle(text));
}

/// Le catalogue en images : reconnaissable sans lire.
class _Grid extends StatelessWidget {
  const _Grid({required this.items, required this.selected, required this.onPick});

  final List<PpeItem> items;
  final String? selected;
  final ValueChanged<PpeItem> onPick;

  @override
  Widget build(BuildContext context) => GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 0.95 / MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6),
        children: [
          for (final i in items)
            Semantics(
              button: true,
              selected: i.key == selected,
              child: Pressable(
                key: Key('item-${i.key}'),
                onTap: () => onPick(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: i.key == selected ? SafeLensColors.softOrange : SafeLensColors.card,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: i.key == selected ? SafeLensColors.orange : SafeLensColors.line, width: i.key == selected ? 2 : 1.4),
                  ),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    AppIcon(ppeIcon(i.key), size: 30, color: i.key == selected ? SafeLensColors.orange : SafeLensColors.petrol),
                    const SizedBox(height: 8),
                    Flexible(
                      child: Text(ppeLabel(i.key), textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, height: 1.2)),
                    ),
                  ]),
                ),
              ),
            ),
        ],
      );
}
