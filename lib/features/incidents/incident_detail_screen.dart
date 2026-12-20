import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/theme.dart';
import 'incident.dart';
import 'incidents_repository.dart';
import 'widgets/badges.dart';

class IncidentDetailScreen extends StatefulWidget {
  const IncidentDetailScreen({super.key, required this.repository, required this.incidentId});

  final IncidentsRepository repository;
  final String incidentId;

  @override
  State<IncidentDetailScreen> createState() => _IncidentDetailScreenState();
}

class _IncidentDetailScreenState extends State<IncidentDetailScreen> {
  Incident? _incident;
  String? _error;
  bool _busy = false;
  Map<String, String> _headers = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final h = await widget.repository.api.authHeaders();
      final i = await widget.repository.get(widget.incidentId);
      if (mounted) {
        setState(() {
          _headers = h;
          _incident = i;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _resubmit() async {
    setState(() => _busy = true);
    try {
      final i = await widget.repository.transition(widget.incidentId, IncidentStatus.submitted);
      if (!mounted) return;
      setState(() => _incident = i);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Rapport renvoyé au superviseur')));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editDescription() async {
    final i = _incident!;
    final ctrl = TextEditingController(text: i.description);
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Corriger la description'),
        content: TextField(controller: ctrl, minLines: 4, maxLines: 8, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(100, 44)),
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    if (text == null || text.trim() == i.description) return;
    try {
      final updated = await widget.repository.update(i.id, {'description': text.trim()});
      if (mounted) setState(() => _incident = updated);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final i = _incident;
    return Scaffold(
      appBar: AppBar(title: Text(i?.reference ?? 'Signalement')),
      body: i == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.all(16), children: [
                Text(i.title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  StatusChip(i.status),
                  SeverityDot(i.severity),
                  Text(i.type.label, style: const TextStyle(color: SafeLensColors.muted)),
                ]),
                if (i.status == IncidentStatus.returned) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: const Color(0xFFFEF3F2), borderRadius: BorderRadius.circular(12)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('À corriger', style: TextStyle(fontWeight: FontWeight.w700, color: SafeLensColors.critical)),
                      const SizedBox(height: 4),
                      Text(i.returnComment ?? 'Le superviseur a renvoyé ce rapport.'),
                    ]),
                  ),
                ],
                if (i.photos.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 140,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: i.photos.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (_, n) => ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(
                          widget.repository.api.absolute(i.photos[n].url),
                          headers: _headers,
                          width: 180,
                          height: 140,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            width: 180, color: const Color(0xFFE3E8EF), child: const Icon(Icons.broken_image_outlined)),
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                _Card(title: 'Description', trailing: i.canEdit
                    ? IconButton(tooltip: 'Corriger', onPressed: _editDescription, icon: const Icon(Icons.edit_outlined))
                    : null,
                  child: Text(i.description.isEmpty ? 'Aucune description.' : i.description),
                ),
                for (final a in i.audios)
                  _Card(
                    title: 'Note vocale',
                    child: Text(switch (a.transcriptStatus) {
                      'done' => a.transcriptText.isEmpty ? '(rien de compréhensible)' : '« ${a.transcriptText} »',
                      'pending' => 'Transcription en cours… tirez pour actualiser.',
                      'failed' => 'Transcription impossible.',
                      _ => 'Transcription non disponible.',
                    }),
                  ),
                _Card(
                  title: 'Informations',
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _fact('Date', formatDateTime(i.occurredAt)),
                    if (i.place.isNotEmpty) _fact('Lieu', i.place),
                    if (i.lat != null) _fact('GPS', '${i.lat!.toStringAsFixed(5)}, ${i.lng!.toStringAsFixed(5)}'),
                  ]),
                ),
                _Card(
                  title: 'Historique',
                  child: Column(children: [
                    for (final h in i.history.reversed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          StatusChip(h.to),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${h.by} · ${formatDateTime(h.at)}', style: const TextStyle(fontSize: 13, color: SafeLensColors.muted)),
                              if (h.comment != null && h.comment!.isNotEmpty) Text(h.comment!),
                            ]),
                          ),
                        ]),
                      ),
                  ]),
                ),
                if (_error != null) Text(_error!, style: const TextStyle(color: SafeLensColors.critical)),
              ]),
            ),
      bottomNavigationBar: i != null && i.allowedTransitions.contains(IncidentStatus.submitted)
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  onPressed: _busy ? null : _resubmit,
                  icon: const Icon(Icons.send),
                  label: Text(i.status == IncidentStatus.returned ? 'Renvoyer au superviseur' : 'Envoyer'),
                ),
              ),
            )
          : null,
    );
  }

  Widget _fact(String k, String v) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(children: [
          SizedBox(width: 60, child: Text(k, style: const TextStyle(color: SafeLensColors.muted))),
          Expanded(child: Text(v)),
        ]),
      );
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.child, this.trailing});

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Card(
        elevation: 0,
        color: Colors.white,
        margin: const EdgeInsets.only(bottom: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Color(0xFFE3E8EF))),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700))),
              if (trailing != null) trailing!,
            ]),
            const SizedBox(height: 6),
            Padding(padding: const EdgeInsets.only(right: 8), child: child),
          ]),
        ),
      );
}
