import 'dart:io';
import '../../core/i18n.dart';
import '../../core/live.dart';

import 'package:flutter/material.dart';
import '../../core/animate.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/api_client.dart';
import '../../core/icons.dart';

import '../../core/motion.dart';
import '../../core/photo_view.dart';
import '../../core/sheets.dart';
import '../../core/success.dart';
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

class ActionsScreenState extends State<ActionsScreen> with LiveScreen {
  @override
  Live get live => widget.repository.api.live;
  @override
  Set<String> get liveTopics => const {'actions'};
  @override
  void onLive() => reload();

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
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _open(BuildContext from, CorrectiveAction a) async {
    final changed = await openFrom<bool>(
        from, (_) => ActionDetailScreen(repository: widget.repository, action: a, picker: widget.picker));
    if (changed == true) reload();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final todo = items?.where((a) => a.status == ActionStatus.open).length ?? 0;
    final summary = items == null ? tr('Chargement…') : todo == 0 ? tr('Rien à faire pour l’instant') : tr('{0} action{1} à réaliser', [todo, todo > 1 ? 's' : '']);
    return RefreshIndicator.adaptive(
      onRefresh: reload,
      color: SafeLensColors.orange,
      child: CustomScrollView(slivers: [
        if (isIos) LargeTitle(title: tr('Mes actions'), subtitle: summary) else SliverToBoxAdapter(
          child: SizedBox(
            height: 170,
            child: GradientHeader(
              photo: Photos.flare,
              dust: Dust.embers,
              overlay: SafeLensGradients.photoPetrol,
              alignment: const Alignment(0.3, -0.6),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 0),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('Mes actions'), style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(summary, style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 14)),
                  ]),
                ),
              ),
            ),
          ),
        ),
        if (_error != null)
          SliverToBoxAdapter(child: EmptyState(icon: Icons.wifi_off_rounded, text: _error!, photo: Photos.platform, action: tr('Réessayer'), onAction: reload))
        else if (items == null)
          const SliverToBoxAdapter(child: SkeletonList())
        else if (items.isEmpty)
          SliverToBoxAdapter(child: EmptyState(icon: Icons.task_alt_rounded, text: tr('Aucune action ne vous est confiée.')))
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
            sliver: SliverList.separated(
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (_, n) => _ActionCard(action: items[n], onTap: (from) => _open(from, items[n]))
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
  final void Function(BuildContext from) onTap;

  @override
  Widget build(BuildContext context) {
    final a = action;
    return AppCard(
      key: Key('action-${a.id}'),
      onTap: () => onTap(context),
      child: Row(children: [
        Container(width: 5, height: 58, decoration: BoxDecoration(color: a.color, borderRadius: BorderRadius.circular(4))),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(a.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text('${a.incidentReference} · ${a.siteName ?? a.place}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: SafeLensColors.muted, fontSize: 12)),
            const SizedBox(height: 6),
            Row(children: [
              AppIcon(Icons.event_outlined, size: 14, color: a.overdue ? SafeLensColors.red : SafeLensColors.muted),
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
        child: Text(text, style: TextStyle(color: SafeLensColors.readable(color, on: Color.alphaBlend(color.withValues(alpha: 0.13), SafeLensColors.card)), fontSize: 11.5, fontWeight: FontWeight.w700)),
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
      await showSuccess(context, title: tr('Action réalisée'), subtitle: tr('Action envoyée pour vérification'));
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _accept() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repository.verify(widget.action.id, accepted: true);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reject() async {
    final a = await askText<CorrectiveAction>(context,
        title: tr('Action à refaire'),
        hint: widget.action.title,
        label: tr('Ce qui reste à faire'),
        required: true,
        quick: const ['Photo pas assez claire', 'Travail incomplet', 'Le danger est toujours là'],
        action: tr('Renvoyer'),
        onSend: (t) => widget.repository.verify(widget.action.id, accepted: false, comment: t));
    if (a != null && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.action;
    return Scaffold(
      appBar: TopBar(title: a.incidentReference),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Pill(text: a.statusLabel, color: a.color),
            const SizedBox(height: 10),
            Text(a.title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
            if (a.description.isNotEmpty) ...[const SizedBox(height: 6), Text(a.description)],
            const SizedBox(height: 12),
            _Line(Icons.event_outlined, tr('Échéance : {0}', [formatDay(a.dueDate)]), color: a.overdue ? SafeLensColors.red : null),
            _Line(Icons.report_gmailerrorred_outlined, a.incidentTitle),
            _Line(Icons.place_outlined, [a.siteName, a.place].whereType<String>().where((s) => s.isNotEmpty).join(' · ')),
            if (!a.canComplete && a.assignee != null) _Line(Icons.assignment_ind_outlined, tr('Confiée à {0}', [a.assignee])),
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
        if (!a.canComplete) ...[
          if (a.proofUrl != null) ...[
            SectionTitle(tr('Preuve de réalisation')),
            const SizedBox(height: 10),
            _Proof(api: widget.repository.api, path: a.proofUrl!),
            const SizedBox(height: 12),
          ],
          AppCard(
            child: Text(
              switch (a.status) {
                ActionStatus.open => tr('{0} doit encore la réaliser.', [a.assignee ?? '—']),
                ActionStatus.done when a.canVerify => a.completionNote.isEmpty ? tr('{0} a terminé, sans remarque.', [a.assignee ?? '—']) : '${a.assignee ?? '—'} : « ${a.completionNote} »',
                ActionStatus.done => tr('Preuve envoyée{0}. En attente de vérification.', [a.completionNote.isEmpty ? '' : ' : « ${a.completionNote} »']),
                ActionStatus.verified => tr('Action validée par le superviseur. Merci !'),
              },
              style: TextStyle(color: a.canVerify ? SafeLensColors.ink : SafeLensColors.muted, height: 1.4),
            ),
          ),
          if (a.canVerify) ...[
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: const TextStyle(color: SafeLensColors.red))),
            const SizedBox(height: 18),
            Row(children: [
              Expanded(
                flex: 2,
                child: OutlinedButton(
                  key: const Key('reject-action'),
                  onPressed: _busy ? null : _reject,
                  style: OutlinedButton.styleFrom(minimumSize: Size.fromHeight(isIos ? 52 : 56), padding: const EdgeInsets.symmetric(horizontal: 8), foregroundColor: SafeLensColors.ink, side: isIos ? BorderSide.none : BorderSide(color: SafeLensColors.line, width: 1.5)),
                  child: Text(tr('À refaire'), textAlign: TextAlign.center),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(flex: 3, child: GradientButton(key: const Key('verify-action'), label: tr('Valider l’action'), icon: Icons.check_rounded, busy: _busy, onPressed: _accept)),
            ]),
          ],
        ] else ...[
          SectionTitle(tr('Preuve de réalisation')),
          const SizedBox(height: 10),
          Pressable(
            onTap: _busy ? null : () => _take(ImageSource.camera),
            child: Container(
              key: const Key('proof-photo'),
              height: 190,
              decoration: BoxDecoration(
                color: SafeLensColors.softOrange,
                borderRadius: BorderRadius.circular(SafeLensRadius.card),
                border: Border.all(color: SafeLensColors.orange.withValues(alpha: 0.35), width: 1.5),
              ),
              clipBehavior: Clip.antiAlias,
              child: _photo == null
                  ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      const AppIcon(Icons.photo_camera_rounded, color: SafeLensColors.orange, size: 40),
                      const SizedBox(height: 8),
                      Text(tr('Photographier le résultat'), style: const TextStyle(color: SafeLensColors.orange, fontWeight: FontWeight.w700)),
                    ])
                  : Image.file(File(_photo!), fit: BoxFit.cover, width: double.infinity),
            ),
          ),
          TextButton.icon(
            onPressed: _busy ? null : () => _take(ImageSource.gallery),
            icon: const AppIcon(Icons.photo_library_outlined),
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

/// Photo du travail terminé.
class _Proof extends StatelessWidget {
  const _Proof({required this.api, required this.path});
  final ApiClient api;
  final String path;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(SafeLensRadius.card),
        child: SizedBox(
          key: const Key('proof'),
          height: 240,
          child: FutureBuilder<Map<String, String>>(
            future: api.authHeaders(),
            builder: (_, h) => !h.hasData
                ? ColoredBox(color: SafeLensColors.line)
                : Semantics(
                    button: true,
                    label: tr('Agrandir la photo'),
                    child: GestureDetector(
                      onTap: () => openPhoto(context, api.absolute(path), h.data!),
                      child: Image.network(api.absolute(path), headers: h.data, fit: BoxFit.cover, width: double.infinity,
                          errorBuilder: (_, __, ___) => ColoredBox(color: SafeLensColors.line, child: Center(child: AppIcon(Icons.image_not_supported_outlined, color: SafeLensColors.muted, size: 34)))),
                    ),
                  ),
          ),
        ),
      );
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
            AppIcon(icon, size: 17, color: color ?? SafeLensColors.muted),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: TextStyle(color: color ?? SafeLensColors.ink, fontWeight: color == null ? FontWeight.w500 : FontWeight.w700))),
          ]),
        );
}

String formatDay(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
