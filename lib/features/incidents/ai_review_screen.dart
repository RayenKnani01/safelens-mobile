import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'incident.dart';
import 'incidents_repository.dart';

/// Relecture de la proposition de l'IA : rien n'est envoyé sans validation de l'inspecteur.
/// Renvoie les champs retenus (ou null si l'inspecteur revient en arrière).
class AiReviewScreen extends StatefulWidget {
  const AiReviewScreen({super.key, required this.incident});

  final Incident incident;

  @override
  State<AiReviewScreen> createState() => _AiReviewScreenState();
}

class _AiReviewScreenState extends State<AiReviewScreen> {
  final _formKey = GlobalKey<FormState>();
  late final AiDraft ai = widget.incident.aiDraft;
  late final _title = TextEditingController(text: ai.title ?? widget.incident.title);
  late final _description = TextEditingController(text: ai.description ?? widget.incident.description);
  late final _answers = [for (final _ in ai.questions) TextEditingController()];
  late IncidentType _type = ai.type ?? widget.incident.type;
  late Severity _severity = ai.suggestedSeverity ?? widget.incident.severity;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    for (final c in _answers) {
      c.dispose();
    }
    super.dispose();
  }

  /// La description finale inclut les réponses aux questions de l'IA.
  String get _finalDescription {
    final qa = [
      for (var i = 0; i < ai.questions.length; i++)
        if (_answers[i].text.trim().isNotEmpty) '${ai.questions[i]} ${_answers[i].text.trim()}',
    ];
    return [_description.text.trim(), ...qa].where((s) => s.isNotEmpty).join('\n');
  }

  void _send() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      AcceptedFields(title: _title.text, description: _finalDescription, type: _type, severity: _severity),
    );
  }

  @override
  Widget build(BuildContext context) {
    final detected = ai.detectionSummary;
    return Scaffold(
      appBar: AppBar(title: const Text('Vérifier le rapport')),
      body: Form(
        key: _formKey,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(12)),
            child: const Row(children: [
              Icon(Icons.auto_awesome, color: Color(0xFF1D4ED8)),
              SizedBox(width: 10),
              Expanded(child: Text('Proposé par l’IA à partir de vos photos et de votre note. Vérifiez et corrigez avant d’envoyer.')),
            ]),
          ),
          if (detected.isNotEmpty || ai.hazards.isNotEmpty) ...[
            const SizedBox(height: 16),
            const _Label('Dangers repérés'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final d in detected)
                Chip(avatar: const Icon(Icons.center_focus_strong, size: 18), label: Text(d), visualDensity: VisualDensity.compact),
              for (final h in ai.hazards)
                Chip(avatar: const Icon(Icons.warning_amber, size: 18), label: Text(h), visualDensity: VisualDensity.compact),
            ]),
          ],
          if (!ai.detectionRan)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Détection d’images pas encore disponible : proposition basée sur la note vocale.',
                  style: TextStyle(color: SafeLensColors.muted, fontSize: 13)),
            ),
          const SizedBox(height: 16),
          TextFormField(
            key: const Key('ai-title'),
            controller: _title,
            maxLength: 150,
            decoration: const InputDecoration(labelText: 'Titre'),
            validator: (v) => (v == null || v.trim().length < 3) ? 'Au moins 3 caractères' : null,
          ),
          const SizedBox(height: 8),
          TextFormField(
            key: const Key('ai-description'),
            controller: _description,
            minLines: 3,
            maxLines: 8,
            decoration: const InputDecoration(labelText: 'Description', alignLabelWithHint: true),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<IncidentType>(
            initialValue: _type,
            decoration: const InputDecoration(labelText: 'Type'),
            items: [
              for (final t in IncidentType.values)
                DropdownMenuItem(value: t, child: Row(children: [Icon(t.icon, size: 20), const SizedBox(width: 10), Text(t.label)])),
            ],
            onChanged: (t) => setState(() => _type = t ?? _type),
          ),
          const SizedBox(height: 16),
          const _Label('Gravité'),
          SegmentedButton<Severity>(
            key: const Key('ai-severity'),
            segments: [for (final s in Severity.values) ButtonSegment(value: s, label: Text(s.label))],
            selected: {_severity},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _severity = s.first),
          ),
          if (ai.riskReason != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Suggérée : ${ai.suggestedSeverity?.label ?? '—'} (${ai.riskReason})',
                style: const TextStyle(color: SafeLensColors.muted, fontSize: 13),
              ),
            ),
          if (ai.questions.isNotEmpty) ...[
            const SizedBox(height: 20),
            const _Label('L’IA a besoin de précisions'),
            for (var i = 0; i < ai.questions.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TextFormField(
                  key: Key('ai-answer-$i'),
                  controller: _answers[i],
                  decoration: InputDecoration(labelText: ai.questions[i]),
                ),
              ),
          ],
          if (ai.actions.isNotEmpty) ...[
            const SizedBox(height: 16),
            const _Label('Actions immédiates suggérées'),
            for (final a in ai.actions)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('•  '),
                  Expanded(child: Text(a)),
                ]),
              ),
          ],
        ]),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            key: const Key('ai-send'),
            onPressed: _send,
            icon: const Icon(Icons.send),
            label: const Text('Valider et envoyer', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          ),
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700)),
      );
}
