import 'dart:io';

import 'package:flutter/material.dart';
import '../../core/animate.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/adaptive.dart';
import '../../core/icons.dart';
import '../../core/live.dart';

import '../../core/i18n.dart';
import '../../core/motion.dart';
import '../../core/photo_view.dart';
import '../../core/success.dart';
import '../../core/sheets.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'inspection.dart';

String _day(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Mes inspections planifiées, puis celles déjà rendues.
class InspectionsScreen extends StatefulWidget {
  const InspectionsScreen({super.key, required this.repository, this.picker});
  final InspectionsRepository repository;
  final ImagePicker? picker;

  @override
  State<InspectionsScreen> createState() => _InspectionsScreenState();
}

class _InspectionsScreenState extends State<InspectionsScreen> with LiveScreen {
  @override
  Live get live => widget.repository.api.live;
  @override
  Set<String> get liveTopics => const {'inspections'};
  @override
  void onLive() => _load();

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
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _open(Inspection i, {BuildContext? from}) async {
    Widget form(BuildContext _) => InspectionFormScreen(repository: widget.repository, inspection: i, picker: widget.picker);
    final opened = from == null ? Navigator.push<bool>(context, appRoute(form)) : openFrom<bool>(from, form);
    if (await opened == true) _load();
  }

  /// Inspection sur place : l'inspecteur choisit une check-list et la remplit tout de suite.
  Future<void> _startSpontaneous() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final lists = await widget.repository.checklists();
      if (!mounted) return;
      final chosen = await showAppSheet<Checklist>(
        context,
        (_) => SafeArea(
          child: ListView(shrinkWrap: true, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
              child: Text(tr('Quelle check-list ?'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ),
            for (final c in lists)
              ListTile(
                key: Key('checklist-${c.id}'),
                leading: const AppIcon(Icons.checklist_rounded),
                title: Text(c.name),
                subtitle: Text(tr('{0} points', [c.items])),
                onTap: () => Navigator.pop(context, c),
              ),
          ]),
        ),
      );
      if (chosen == null) return;
      final i = await widget.repository.start(chosen.id);
      if (!mounted) return;
      await _open(i);
      _load();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(errorText(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final todo = items?.where((i) => !i.done).length ?? 0;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('start-inspection'),
        onPressed: _startSpontaneous,
        icon: const AppIcon(Icons.add_task_rounded),
        label: Text(tr('Inspection sur place')),
      ),
      body: RefreshIndicator.adaptive(
        onRefresh: _load,
        color: SafeLensColors.orange,
        edgeOffset: 160,
        child: CustomScrollView(slivers: [
          PhotoAppBar(
            title: tr('Mes inspections'),
            subtitle: items == null ? tr('Chargement…') : tr('{0} à faire', [todo]),
            photo: Photos.rig,
            dust: Dust.none,
          ),
          if (items == null && _error != null)
            SliverToBoxAdapter(
                child: EmptyState(icon: Icons.wifi_off_rounded, text: _error!, photo: Photos.platform, action: tr('Réessayer'), onAction: _load))
          else if (items == null)
            const SliverToBoxAdapter(child: SkeletonList())
          else if (items.isEmpty)
            SliverToBoxAdapter(child: EmptyState(icon: Icons.checklist_rounded, text: tr('Aucune inspection planifiée.')))
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
              sliver: SliverList.separated(
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, n) => _InspectionCard(inspection: items[n], onTap: (from) => _open(items[n], from: from))
                    .animate(delay: (50 * n.clamp(0, 8)).ms)
                    .fadeIn(duration: 300.ms)
                    .slideY(begin: 0.15, curve: Curves.easeOutCubic),
              ),
            ),
        ]),
      ),
    );
  }
}

class _InspectionCard extends StatelessWidget {
  const _InspectionCard({required this.inspection, required this.onTap});

  final Inspection inspection;
  final void Function(BuildContext from) onTap;

  @override
  Widget build(BuildContext context) {
    final i = inspection;
    final color = i.done
        ? (i.nonConformities > 0 ? SafeLensColors.amber : SafeLensColors.teal)
        : i.overdue
            ? SafeLensColors.red
            : SafeLensColors.petrol;
    return AppCard(
      key: Key('inspection-${i.id}'),
      onTap: () => onTap(context),
      child: Row(children: [
        SoftIcon(i.done ? Icons.fact_check_rounded : Icons.checklist_rounded, color: color, background: color.withValues(alpha: 0.12), size: 22),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(i.title, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text([if (i.siteName != null) i.siteName!, tr('échéance {0}', [_day(i.dueDate)])].join(' · '),
                style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5)),
          ]),
        ),
        Text(
          i.done ? '${i.score ?? '—'} %' : i.overdue ? tr('En retard') : tr('À faire'),
          style: TextStyle(color: SafeLensColors.readable(color), fontWeight: FontWeight.w700),
        ),
      ]),
    );
  }
}

/// Remplir une inspection : Conforme / Non conforme / N/A pour chaque point.
/// Un point non conforme demande un commentaire ; il ouvre un incident à l'envoi.
class InspectionFormScreen extends StatefulWidget {
  const InspectionFormScreen({super.key, required this.repository, required this.inspection, this.picker});
  final InspectionsRepository repository;
  final Inspection inspection;
  final ImagePicker? picker;

  @override
  State<InspectionFormScreen> createState() => _InspectionFormScreenState();
}

class _InspectionFormScreenState extends State<InspectionFormScreen> {
  late final Map<String, Answer> _values = {for (final e in widget.inspection.answers.entries) e.key: e.value.value};
  late final Map<String, TextEditingController> _comments = {
    for (final i in widget.inspection.items) i.key: TextEditingController(text: widget.inspection.answers[i.key]?.comment ?? ''),
  };
  final _note = TextEditingController();
  late final ImagePicker _picker = widget.picker ?? ImagePicker();
  /// Photo de chaque écart : clé du point → fichier local (prise ici) ou chemin d'API (déjà envoyée).
  late final Map<String, String> _photos = Map.of(widget.inspection.photos);
  final Set<String> _uploading = {};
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
      if (v == Answer.nok && !_photos.containsKey(i.key)) return tr('Ajoutez une photo pour chaque point non conforme.');
    }
    if (_uploading.isNotEmpty) return tr('Envoi des photos en cours…');
    return null;
  }

  Future<void> _takePhoto(String key, BuildContext from) async {
    final source = await chooseAction<ImageSource>(context, from: from, [
      (value: ImageSource.camera, label: tr('Prendre une photo'), icon: Icons.photo_camera_rounded),
      (value: ImageSource.gallery, label: tr('Choisir dans la galerie'), icon: Icons.photo_library_rounded),
    ]);
    if (source == null) return;
    final x = await _picker.pickImage(source: source, imageQuality: 75, maxWidth: 1600, maxHeight: 1600);
    if (x == null || !mounted) return;
    setState(() {
      _photos[key] = x.path;
      _uploading.add(key);
    });
    try {
      await widget.repository.uploadPhoto(widget.inspection.id, key, x.path);
    } catch (e) {
      if (mounted) {
        setState(() => _photos.remove(key));
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
    } finally {
      if (mounted) setState(() => _uploading.remove(key));
    }
  }

  Widget _photoTile(String key) {
    final p = _photos[key];
    final busy = _uploading.contains(key);
    final Widget thumb = p == null
        ? const SizedBox.shrink()
        : p.startsWith('/inspections/')
            ? FutureBuilder<Map<String, String>>(
                future: widget.repository.api.authHeaders(),
                builder: (_, h) => h.hasData
                    ? GestureDetector(
                        onTap: () => openPhoto(context, widget.repository.api.absolute(p), h.data!),
                        child: Image.network(widget.repository.api.absolute(p), headers: h.data, width: 72, height: 72, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(width: 72, height: 72, color: SafeLensColors.line)),
                      )
                    : const SizedBox(width: 72, height: 72),
              )
            : Image.file(File(p), width: 72, height: 72, fit: BoxFit.cover);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(children: [
        if (p != null) ClipRRect(borderRadius: BorderRadius.circular(10), child: thumb),
        if (p != null) const SizedBox(width: 12),
        if (busy) const Spinner(size: 18),
        if (_editable && !busy)
          Builder(
            builder: (from) => OutlinedButton.icon(
              key: Key('photo-$key'),
              onPressed: () => _takePhoto(key, from),
              icon: AppIcon(p == null ? Icons.add_a_photo_rounded : Icons.cameraswitch_rounded),
              label: Text(p == null ? tr('Photo de l’écart') : tr('Changer')),
            ),
          ),
      ]),
    );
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
      await showSuccess(
        context,
        title: tr('Inspection envoyée'),
        subtitle: r.nonConformities == 0 ? tr('Tout est conforme') : tr('{0} incident(s) ouvert(s)', [r.nonConformities]),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorText(e))));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final insp = widget.inspection;
    final answered = _values.length;
    return Scaffold(
      appBar: TopBar(title: insp.title),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
        children: [
          if (insp.siteName != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(insp.siteName!, style: TextStyle(color: SafeLensColors.muted))),
          if (_editable) LinearProgressIndicator(value: insp.items.isEmpty ? 0 : answered / insp.items.length, minHeight: 6, borderRadius: BorderRadius.circular(6)),
          if (!_editable && insp.done)
            AppCard(child: Text(tr('Score {0} % · {1} écart(s)', [insp.score ?? '—', insp.nonConformities]), style: const TextStyle(fontWeight: FontWeight.w700))),
          const SizedBox(height: 12),
          for (final (n, item) in insp.items.indexed) ...[
            AppCard(
              key: Key('item-${item.key}'),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${n + 1}. ${item.text}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15.5)),
                const SizedBox(height: 10),
                AppSegmented<Answer>(
                  key: Key('answer-${item.key}'),
                  segments: {for (final a in Answer.values) a: answerLabel(a)},
                  value: _values[item.key],
                  onChanged: _editable ? (a) => setState(() => _values[item.key] = a) : null,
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
                  _photoTile(item.key),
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
          ? BottomActions(child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton.icon(
                  key: const Key('send-inspection'),
                  onPressed: _sending ? null : _send,
                  icon: _sending ? const Spinner(size: 18) : const AppIcon(Icons.send_rounded),
                  label: Text(tr('Envoyer l’inspection')),
                ),
              ),
            ))
          : null,
    );
  }
}
