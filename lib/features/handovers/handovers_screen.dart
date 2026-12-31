import 'package:flutter/material.dart';
import '../../core/animate.dart';
import '../../core/adaptive.dart';
import '../../core/icons.dart';
import '../../core/live.dart';

import '../../core/api_client.dart';
import '../../core/offline_cache.dart';
import '../../core/i18n.dart';
import '../../core/motion.dart';
import '../../core/success.dart';
import '../../core/sheets.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../incidents/widgets/voice_recorder.dart';

class Handover {
  Handover({
    required this.id,
    required this.author,
    required this.createdAt,
    required this.status,
    required this.summary,
    required this.inProgress,
    required this.risks,
    required this.toDo,
    required this.acknowledged,
    this.siteName,
  });

  final String id;
  final String author;
  final DateTime createdAt;
  final String status;
  final String summary;
  final List<String> inProgress;
  final List<String> risks;
  final List<String> toDo;
  final bool acknowledged;
  final String? siteName;

  factory Handover.fromJson(Map<String, dynamic> j) {
    List<String> l(String k) => ((j[k] as List?) ?? const []).cast<String>();
    return Handover(
      id: j['id'] as String,
      author: (j['author'] as Map?)?['fullName'] as String? ?? '—',
      createdAt: DateTime.parse(j['createdAt'] as String).toLocal(),
      status: j['status'] as String? ?? 'processing',
      summary: j['summary'] as String? ?? '',
      inProgress: l('inProgress'),
      risks: l('risks'),
      toDo: l('toDo'),
      acknowledged: j['acknowledged'] as bool? ?? false,
      siteName: j['siteName'] as String?,
    );
  }
}

class HandoversRepository {
  HandoversRepository(this.api);
  final ApiClient api;

  Future<List<Handover>> list() async => (await OfflineCache.instance.through('handovers', () => api.getList('/handovers'))).map((j) => Handover.fromJson(j as Map<String, dynamic>)).toList();

  Future<Handover> send(String audioPath, String language) async => Handover.fromJson(
        await api.upload('/handovers', audioPath,
            filename: isWav(audioPath) ? 'passation.wav' : 'passation.m4a',
            contentType: isWav(audioPath) ? 'audio/wav' : 'audio/mp4',
            fields: {'language': language}),
      );

  Future<Handover> ack(String id) async => Handover.fromJson(await api.post('/handovers/$id/ack', null));
}

/// Passation de poste : dernières notes de l'équipe, et enregistrement de la sienne.
class HandoversScreen extends StatefulWidget {
  const HandoversScreen({super.key, required this.repository});
  final HandoversRepository repository;

  @override
  State<HandoversScreen> createState() => _HandoversScreenState();
}

class _HandoversScreenState extends State<HandoversScreen> with LiveScreen {
  @override
  Live get live => widget.repository.api.live;
  @override
  Set<String> get liveTopics => const {'handovers'};
  @override
  void onLive() => _load();

  List<Handover>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await widget.repository.list();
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

  Future<void> _record() async {
    final sent = await showAppSheet<bool>(
      context,
      (_) => _RecordSheet(repository: widget.repository),
    );
    if (sent == true) {
      if (mounted) {
        await showSuccess(context, title: tr('Passation envoyée'), subtitle: tr('Le résumé arrive pour l’équipe suivante.'));
      }
      _load();
      Future.delayed(const Duration(seconds: 20), () => mounted ? _load() : null); // résumé prêt
    }
  }

  Future<void> _ack(Handover h) async {
    try {
      final n = await widget.repository.ack(h.id);
      setState(() => _items = [for (final x in _items!) x.id == n.id ? n : x]);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorText(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('record-handover'),
        onPressed: _record,
        icon: const AppIcon(Icons.mic_rounded),
        label: Text(tr('Ma passation')),
      ),
      body: RefreshIndicator.adaptive(
        onRefresh: _load,
        color: SafeLensColors.orange,
        edgeOffset: 160,
        child: CustomScrollView(slivers: [
          PhotoAppBar(
            title: tr('Passation de poste'),
            subtitle: tr('Ce que l’équipe précédente vous laisse'),
            photo: Photos.platform,
            dust: Dust.embers,
          ),
          if (items == null && _error != null)
            SliverToBoxAdapter(
                child: EmptyState(icon: Icons.wifi_off_rounded, text: _error!, photo: Photos.platform, action: tr('Réessayer'), onAction: _load))
          else if (items == null)
            const SliverToBoxAdapter(child: SkeletonList(count: 3, height: 120))
          else if (items.isEmpty)
            SliverToBoxAdapter(
                child: EmptyState(icon: Icons.record_voice_over_rounded, text: tr('Aucune passation pour l’instant.'), photo: Photos.platform))
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
              sliver: SliverList.separated(
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, n) => _HandoverCard(h: items[n], onAck: () => _ack(items[n]))
                    .animate(delay: (60 * n.clamp(0, 6)).ms)
                    .fadeIn(duration: 300.ms)
                    .slideY(begin: 0.12, curve: Curves.easeOutCubic),
              ),
            ),
        ]),
      ),
    );
  }
}

class _HandoverCard extends StatelessWidget {
  const _HandoverCard({required this.h, required this.onAck});
  final Handover h;
  final VoidCallback onAck;

  @override
  Widget build(BuildContext context) {
    final t = h.createdAt;
    final when = '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    Widget section(String title, List<String> items, Color color) => items.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(fontWeight: FontWeight.w700, color: SafeLensColors.readable(color), fontSize: 13)),
              for (final x in items) Text('• $x'),
            ]),
          );
    return AppCard(
      key: Key('handover-${h.id}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('${h.author} · $when', style: const TextStyle(fontWeight: FontWeight.w700))),
          if (h.status == 'processing') Text(tr('Résumé en cours…'), style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5)),
          if (h.status == 'failed') Text(tr('Échec'), style: TextStyle(color: SafeLensColors.readable(SafeLensColors.red))),
        ]),
        if (h.summary.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(h.summary)),
        section(tr('En cours'), h.inProgress, SafeLensColors.petrol),
        section(tr('Risques'), h.risks, SafeLensColors.red),
        section(tr('À faire'), h.toDo, SafeLensColors.teal),
        if (h.status == 'ready')
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: h.acknowledged
                ? Padding(padding: const EdgeInsets.only(top: 8), child: Text(tr('✓ Lu'), style: TextStyle(color: SafeLensColors.readable(SafeLensColors.teal), fontWeight: FontWeight.w700)))
                : TextButton(key: Key('ack-${h.id}'), onPressed: onAck, child: Text(tr('Accuser réception'))),
          ),
      ]),
    );
  }
}

class _RecordSheet extends StatefulWidget {
  const _RecordSheet({required this.repository});
  final HandoversRepository repository;

  @override
  State<_RecordSheet> createState() => _RecordSheetState();
}

class _RecordSheetState extends State<_RecordSheet> {
  String? _path;
  late String _lang = AppSettings.instance.lang.name;
  bool _sending = false;

  Future<void> _send() async {
    setState(() => _sending = true);
    try {
      await widget.repository.send(_path!, _lang);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _sending = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, isIos ? 6 : 20, 20, 20),
      child: SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('Ma passation de poste'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(tr('Dites ce qui est en cours, les risques et ce qui reste à faire. L’équipe suivante recevra un résumé.'),
              style: TextStyle(color: SafeLensColors.muted)),
          const SizedBox(height: 14),
          AppSegmented<String>(
            segments: {for (final l in AppLang.values) l.name: l.label},
            value: _lang,
            onChanged: (l) => setState(() => _lang = l),
          ),
          const SizedBox(height: 14),
          VoiceRecorder(onChanged: (p) => setState(() => _path = p), maxDuration: const Duration(minutes: 5)),
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const Key('send-handover'),
            onPressed: _path == null || _sending ? null : _send,
            icon: const AppIcon(Icons.send_rounded),
            label: Text(_sending ? tr('Envoi…') : tr('Envoyer')),
          ),
        ]),
      ),
    );
  }
}
