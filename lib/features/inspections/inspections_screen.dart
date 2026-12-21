import 'package:flutter/material.dart';

import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'inspection.dart';

String _day(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Mes inspections planifiées, puis celles déjà rendues.
class InspectionsScreen extends StatefulWidget {
  const InspectionsScreen({super.key, required this.repository});
  final InspectionsRepository repository;

  @override
  State<InspectionsScreen> createState() => _InspectionsScreenState();
}

class _InspectionsScreenState extends State<InspectionsScreen> {
  List<Inspection>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await widget.repository.mine();
      items.sort((a, b) => a.done != b.done ? (a.done ? 1 : -1) : (a.done ? b.dueDate.compareTo(a.dueDate) : a.dueDate.compareTo(b.dueDate)));
      if (mounted) {
        setState(() {
          _items = items;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _open(Inspection i) async {
    final changed = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => InspectionFormScreen(repository: widget.repository, inspection: i)));
    if (changed == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Mes inspections'))),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _error != null && items == null
            ? ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Text(_error!))])
            : items == null
                ? const Center(child: CircularProgressIndicator())
                : items.isEmpty
                    ? ListView(children: [Padding(padding: const EdgeInsets.all(32), child: Center(child: Text(tr('Aucune inspection planifiée.'))))])
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: items.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (_, n) {
                          final i = items[n];
                          final color = i.done ? (i.nonConformities > 0 ? SafeLensColors.amber : SafeLensColors.teal) : i.overdue ? SafeLensColors.red : SafeLensColors.violet;
                          return AppCard(
                            key: Key('inspection-${i.id}'),
                            onTap: () => _open(i),
                            child: Row(children: [
                              SoftIcon(i.done ? Icons.fact_check_rounded : Icons.checklist_rounded, color: color, background: color.withValues(alpha: 0.12), size: 22),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(i.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  const SizedBox(height: 2),
                                  Text([if (i.siteName != null) i.siteName!, tr('échéance {0}', [_day(i.dueDate)])].join(' · '),
                                      style: const TextStyle(color: SafeLensColors.muted, fontSize: 12.5)),
                                ]),
                              ),
                              Text(
                                i.done ? '${i.score ?? '—'} %' : i.overdue ? tr('En retard') : tr('À faire'),
                                style: TextStyle(color: SafeLensColors.readable(color), fontWeight: FontWeight.w800),
                              ),
                            ]),
                          );
                        },
                      ),
      ),
    );
  }
}

/// Remplir une inspection : Conforme / Non conforme / N/A pour chaque point.
/// Un point non conforme demande un commentaire ; il ouvre un incident à l'envoi.
class InspectionFormScreen extends StatefulWidget {
  const InspectionFormScreen({super.key, required this.repository, required this.inspection});
  final InspectionsRepository repository;
  final Inspection inspection;

  @override
  State<InspectionFormScreen> createState() => _InspectionFormScreenState();
}

class _InspectionFormScreenState extends State<InspectionFormScreen> {
  late final Map<String, Answer> _values = {for (final e in widget.inspection.answers.entries) e.key: e.value.value};
  late final Map<String, TextEditingController> _comments = {
    for (final i in widget.inspection.items) i.key: TextEditingController(text: widget.inspection.answers[i.key]?.comment ?? ''),
  };
  final _note = TextEditingController();
  bool _sending = false;

  bool get _editable => widget.inspection.canComplete;

  @override
  void dispose() {
    for (final c in _comments.values) {
      c.dispose();
    }
    _note.dispose();
    super.dispose();
  }

  String? get _missing {
    for (final i in widget.inspection.items) {
      final v = _values[i.key];
      if (v == null) return tr('Répondez à tous les points.');
      if (v == Answer.nok && _comments[i.key]!.text.trim().isEmpty) return tr('Décrivez chaque point non conforme.');
    }
    return null;
  }

  Future<void> _send() async {
    final missing = _missing;
    if (missing != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(missing)));
      return;
    }
    setState(() => _sending = true);
    try {
      final r = await widget.repository.complete(
        widget.inspection.id,
        {for (final e in _values.entries) e.key: (value: e.value, comment: _comments[e.key]!.text)},
        _note.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(r.nonConformities == 0
            ? tr('Inspection envoyée : tout est conforme')
            : tr('Inspection envoyée : {0} incident(s) ouvert(s)', [r.nonConformities])),
      ));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final insp = widget.inspection;
    final answered = _values.length;
    return Scaffold(
      appBar: AppBar(title: Text(insp.title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
        children: [
          if (insp.siteName != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(insp.siteName!, style: const TextStyle(color: SafeLensColors.muted))),
          if (_editable) LinearProgressIndicator(value: insp.items.isEmpty ? 0 : answered / insp.items.length, minHeight: 6, borderRadius: BorderRadius.circular(6)),
          if (!_editable && insp.done)
            AppCard(child: Text(tr('Score {0} % · {1} écart(s)', [insp.score ?? '—', insp.nonConformities]), style: const TextStyle(fontWeight: FontWeight.w800))),
          const SizedBox(height: 12),
          for (final (n, item) in insp.items.indexed) ...[
            AppCard(
              key: Key('item-${item.key}'),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${n + 1}. ${item.text}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15.5)),
                const SizedBox(height: 10),
                SegmentedButton<Answer>(
                  key: Key('answer-${item.key}'),
                  emptySelectionAllowed: true,
                  showSelectedIcon: false,
                  segments: [for (final a in Answer.values) ButtonSegment(value: a, label: Text(answerLabel(a)))],
                  selected: {if (_values[item.key] != null) _values[item.key]!},
                  onSelectionChanged: _editable ? (s) => setState(() => s.isEmpty ? _values.remove(item.key) : _values[item.key] = s.first) : null,
                ),
                if (_values[item.key] == Answer.nok) ...[
                  const SizedBox(height: 10),
                  TextField(
                    key: Key('comment-${item.key}'),
                    controller: _comments[item.key],
                    enabled: _editable,
                    maxLines: 2,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(hintText: tr('Qu’avez-vous constaté ?')),
                  ),
                ],
              ]),
            ),
            const SizedBox(height: 10),
          ],
          if (_editable) TextField(controller: _note, maxLines: 3, decoration: InputDecoration(labelText: tr('Remarque générale (facultatif)'))),
          if (!_editable && insp.note.isNotEmpty) Text(insp.note),
        ],
      ),
      bottomNavigationBar: _editable
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton.icon(
                  key: const Key('send-inspection'),
                  onPressed: _sending ? null : _send,
                  icon: _sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send_rounded),
                  label: Text(tr('Envoyer l’inspection')),
                ),
              ),
            )
          : null,
    );
  }
}
