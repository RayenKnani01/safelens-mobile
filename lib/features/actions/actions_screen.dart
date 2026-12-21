import 'dart:io';
import '../../core/i18n.dart';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/theme.dart';
import '../../core/ui.dart';
import 'corrective_action.dart';

/// Mes actions correctives : à faire (retards en tête), en vérification, validées.
class ActionsScreen extends StatefulWidget {
  const ActionsScreen({super.key, required this.repository, this.picker});

  final ActionsRepository repository;
  final ImagePicker? picker;

  @override
  State<ActionsScreen> createState() => ActionsScreenState();
}

class ActionsScreenState extends State<ActionsScreen> {
  List<CorrectiveAction>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    try {
      final items = await widget.repository.mine();
      items.sort((a, b) {
        int rank(CorrectiveAction x) => x.overdue ? 0 : x.status.index + 1;
        final r = rank(a).compareTo(rank(b));
        return r != 0 ? r : a.dueDate.compareTo(b.dueDate);
      });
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

  Future<void> _open(CorrectiveAction a) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => ActionDetailScreen(repository: widget.repository, action: a, picker: widget.picker)),
    );
    if (changed == true) reload();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final todo = items?.where((a) => a.status == ActionStatus.open).length ?? 0;
    return RefreshIndicator(
      onRefresh: reload,
      color: SafeLensColors.orange,
      child: CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: SizedBox(
            height: 170,
            child: GradientHeader(
              gradient: SafeLensGradients.ai,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 0),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('Mes actions'), style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text(items == null ? tr('Chargement…') : todo == 0 ? tr('Rien à faire pour l’instant 🎉') : tr('{0} action{1} à réaliser', [todo, todo > 1 ? 's' : '']),
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 14)),
                  ]),
                ),
              ),
            ),
          ),
        ),
        if (_error != null)
          SliverToBoxAdapter(child: _Empty(icon: Icons.wifi_off_rounded, text: _error!, onRetry: reload))
        else if (items == null)
          const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())))
        else if (items.isEmpty)
          SliverToBoxAdapter(child: _Empty(icon: Icons.task_alt_rounded, text: tr('Aucune action ne vous est confiée.')))
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
            sliver: SliverList.separated(
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (_, n) => _ActionCard(action: items[n], onTap: () => _open(items[n]))
                  .animate(delay: (50 * n.clamp(0, 8)).ms)
                  .fadeIn(duration: 300.ms)
                  .slideY(begin: 0.15),
            ),
          ),
      ]),
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({required this.action, required this.onTap});

  final CorrectiveAction action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final a = action;
    return AppCard(
      key: Key('action-${a.id}'),
      onTap: onTap,
      child: Row(children: [
        Container(width: 5, height: 58, decoration: BoxDecoration(color: a.color, borderRadius: BorderRadius.circular(4))),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (a.fromAi) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.auto_awesome, size: 14, color: SafeLensColors.violet)),
              Expanded(child: Text(a.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
            ]),
            const SizedBox(height: 4),
            Text('${a.incidentReference} · ${a.siteName ?? a.place}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: SafeLensColors.muted, fontSize: 12)),
            const SizedBox(height: 6),
            Row(children: [
              Icon(Icons.event_outlined, size: 14, color: a.overdue ? SafeLensColors.red : SafeLensColors.muted),
              const SizedBox(width: 4),
              Text(formatDay(a.dueDate),
                  style: TextStyle(fontSize: 12, color: a.overdue ? SafeLensColors.red : SafeLensColors.muted, fontWeight: FontWeight.w600)),
              const Spacer(),
              _Pill(text: a.statusLabel, color: a.color),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(999)),
        child: Text(text, style: TextStyle(color: SafeLensColors.readable(color, on: Color.alphaBlend(color.withValues(alpha: 0.13), Colors.white)), fontSize: 11.5, fontWeight: FontWeight.w700)),
      );
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.text, this.onRetry});

  final IconData icon;
  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(40),
        child: Column(children: [
          Icon(icon, size: 48, color: SafeLensColors.muted),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(color: SafeLensColors.muted)),
          if (onRetry != null) TextButton(onPressed: onRetry, child: Text(tr('Réessayer'))),
        ]),
      );
}

/// Réaliser une action : photo preuve obligatoire + note.
class ActionDetailScreen extends StatefulWidget {
  const ActionDetailScreen({super.key, required this.repository, required this.action, this.picker});

  final ActionsRepository repository;
  final CorrectiveAction action;
  final ImagePicker? picker;

  @override
  State<ActionDetailScreen> createState() => _ActionDetailScreenState();
}

class _ActionDetailScreenState extends State<ActionDetailScreen> {
  late final ImagePicker _picker = widget.picker ?? ImagePicker();
  final _note = TextEditingController();
  String? _photo;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _take(ImageSource source) async {
    final x = await _picker.pickImage(source: source, imageQuality: 80, maxWidth: 1920);
    if (x != null) setState(() => _photo = x.path);
  }

  Future<void> _submit() async {
    final photo = _photo;
    if (photo == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repository.complete(widget.action.id, photo, _note.text.trim());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Action envoyée pour vérification'))));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.action;
    return Scaffold(
      appBar: AppBar(title: Text(a.incidentReference)),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              _Pill(text: a.statusLabel, color: a.color),
              if (a.fromAi) ...[
                const SizedBox(width: 8),
                _Pill(text: tr('✦ Proposée par l’IA'), color: SafeLensColors.violet),
              ],
            ]),
            const SizedBox(height: 10),
            Text(a.title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            if (a.description.isNotEmpty) ...[const SizedBox(height: 6), Text(a.description)],
            const SizedBox(height: 12),
            _Line(Icons.event_outlined, tr('Échéance : {0}', [formatDay(a.dueDate)]), color: a.overdue ? SafeLensColors.red : null),
            _Line(Icons.report_gmailerrorred_outlined, a.incidentTitle),
            _Line(Icons.place_outlined, [a.siteName, a.place].whereType<String>().where((s) => s.isNotEmpty).join(' · ')),
            if (a.createdBy != null) _Line(Icons.person_outline, tr('Assignée par {0}', [a.createdBy])),
          ]),
        ),
        if (a.rejectedComment != null && a.status == ActionStatus.open) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: SafeLensColors.softAmber, borderRadius: BorderRadius.circular(16)),
            child: Text(tr('À reprendre : {0}', [a.rejectedComment]), style: const TextStyle(color: Color(0xFF9A6200), fontWeight: FontWeight.w600)),
          ),
        ],
        const SizedBox(height: 18),
        if (!a.canComplete)
          AppCard(
            child: Text(
              a.status == ActionStatus.done
                  ? tr('Preuve envoyée{0}. En attente de vérification.', [a.completionNote.isEmpty ? '' : ' : « ${a.completionNote} »'])
                  : tr('Action validée par le superviseur. Merci !'),
              style: const TextStyle(color: SafeLensColors.muted),
            ),
          )
        else ...[
          SectionTitle(tr('Preuve de réalisation')),
          const SizedBox(height: 10),
          Pressable(
            onTap: _busy ? null : () => _take(ImageSource.camera),
            child: Container(
              key: const Key('proof-photo'),
              height: 190,
              decoration: BoxDecoration(
                color: SafeLensColors.softOrange,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: SafeLensColors.orange.withValues(alpha: 0.35), width: 1.5),
              ),
              clipBehavior: Clip.antiAlias,
              child: _photo == null
                  ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      const Icon(Icons.photo_camera_rounded, color: SafeLensColors.orange, size: 40),
                      const SizedBox(height: 8),
                      Text(tr('Photographier le résultat'), style: const TextStyle(color: SafeLensColors.orange, fontWeight: FontWeight.w700)),
                    ])
                  : Image.file(File(_photo!), fit: BoxFit.cover, width: double.infinity),
            ),
          ),
          TextButton.icon(
            onPressed: _busy ? null : () => _take(ImageSource.gallery),
            icon: const Icon(Icons.photo_library_outlined),
            label: Text(tr('Choisir dans la galerie')),
          ),
          const SizedBox(height: 6),
          TextField(
            key: const Key('proof-note'),
            controller: _note,
            minLines: 2,
            maxLines: 5,
            decoration: InputDecoration(labelText: tr('Note (facultatif)'), hintText: tr('Ce qui a été fait')),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(color: SafeLensColors.red)),
          ],
          const SizedBox(height: 18),
          GradientButton(
            key: const Key('complete-action'),
            label: _photo == null ? tr('Ajoutez une photo preuve') : tr('Action réalisée'),
            icon: Icons.check_rounded,
            busy: _busy,
            onPressed: _photo == null ? null : _submit,
          ),
        ],
      ]),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.icon, this.text, {this.color});

  final IconData icon;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => text.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(children: [
            Icon(icon, size: 17, color: color ?? SafeLensColors.muted),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: TextStyle(color: color ?? SafeLensColors.ink, fontWeight: color == null ? FontWeight.w500 : FontWeight.w700))),
          ]),
        );
}

String formatDay(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
