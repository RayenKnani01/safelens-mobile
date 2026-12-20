import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../incident.dart';
import '../incidents_repository.dart';

const _blue = Color(0xFF1D4ED8);
const _blueBg = Color(0xFFEFF6FF);

/// Petit badge « IA » posé sur un champ rempli par l'IA (disparaît dès que l'inspecteur le modifie).
class AiBadge extends StatelessWidget {
  const AiBadge({super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Tooltip(
          message: 'Proposé par l’IA : modifiable',
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: _blueBg, borderRadius: BorderRadius.circular(6)),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.auto_awesome, size: 12, color: _blue),
              SizedBox(width: 3),
              Text('IA', style: TextStyle(color: _blue, fontWeight: FontWeight.w700, fontSize: 11)),
            ]),
          ),
        ),
      );
}

/// Encadré d'analyse IA du formulaire : état, dangers repérés, questions, actions suggérées.
class AiPanel extends StatelessWidget {
  const AiPanel({
    super.key,
    required this.hasMedia,
    required this.analyzing,
    required this.step,
    required this.error,
    required this.draft,
    required this.answers,
    this.onRetry,
  });

  final bool hasMedia;
  final bool analyzing;
  final SubmitStep? step;
  final String? error;
  final AiDraft? draft;
  final Map<String, TextEditingController> answers;
  final VoidCallback? onRetry;

  String get _stepLabel => switch (step) {
        SubmitStep.uploadingPhotos => 'Envoi des photos…',
        SubmitStep.uploadingAudio => 'Envoi de la note vocale…',
        SubmitStep.transcribing => 'Transcription de la note…',
        SubmitStep.analyzing => 'L’IA analyse vos photos et votre note…',
        _ => 'Préparation…',
      };

  @override
  Widget build(BuildContext context) {
    final ai = draft;
    final children = <Widget>[];

    if (!hasMedia && ai == null) {
      children.add(const _Line(
        icon: Icons.auto_awesome,
        text: 'Ajoutez une photo ou une note vocale : l’IA proposera le titre, le type, la gravité et la description.',
      ));
    } else if (analyzing) {
      children.addAll([
        _Line(icon: Icons.auto_awesome, text: _stepLabel, key: const Key('ai-progress')),
        const SizedBox(height: 10),
        const LinearProgressIndicator(minHeight: 3, color: _blue, backgroundColor: Colors.white),
        const SizedBox(height: 8),
        const Text('Vous pouvez continuer à remplir le formulaire.', style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5)),
      ]);
    } else if (error != null) {
      children.add(_Retry(text: 'Analyse impossible : $error', onRetry: onRetry));
    } else if (ai != null && !ai.isReady && ai.status != 'pending') {
      children.add(_Retry(
        text: ai.status == 'unavailable'
            ? (ai.error ?? 'IA indisponible pour le moment : remplissez le formulaire, il sera envoyé normalement.')
            : 'L’analyse n’a pas abouti : remplissez le formulaire, ou réessayez.',
        onRetry: onRetry,
      ));
    }

    if (ai != null && ai.isReady && !analyzing) {
      children.add(const _Line(
        key: Key('ai-ready'),
        icon: Icons.check_circle_outline,
        text: 'Les champs marqués « IA » ont été complétés : vérifiez-les et corrigez si besoin.',
      ));
    }

    if (ai != null && ai.isReady) {
      final detected = ai.detectionSummary;
      if (detected.isNotEmpty || ai.hazards.isNotEmpty) {
        children.addAll([
          const SizedBox(height: 12),
          const _Title('Dangers repérés'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final d in detected) _chip(Icons.center_focus_strong, d),
            for (final h in ai.hazards) _chip(Icons.warning_amber, h),
          ]),
        ]);
      }
      if (!ai.detectionRan) {
        children.add(const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text('Détection sur les photos pas encore disponible : proposition basée sur la note vocale.',
              style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5)),
        ));
      }
      if (ai.riskJustification != null) {
        children.addAll([
          const SizedBox(height: 12),
          const _Title('Pourquoi cette gravité'),
          Text(ai.riskJustification!, style: const TextStyle(fontSize: 13.5)),
        ]);
      }
      if (ai.questions.isNotEmpty) {
        children.addAll([
          const SizedBox(height: 12),
          const _Title('Précisions demandées'),
          for (var i = 0; i < ai.questions.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextField(
                key: Key('ai-answer-$i'),
                controller: answers[ai.questions[i]],
                decoration: InputDecoration(labelText: ai.questions[i], isDense: true, fillColor: Colors.white, filled: true),
              ),
            ),
        ]);
      }
      if (ai.actions.isNotEmpty) {
        children.addAll([
          const SizedBox(height: 12),
          const _Title('Actions immédiates suggérées'),
          for (final a in ai.actions)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('•  '),
                Expanded(child: Text(a, style: const TextStyle(fontSize: 13.5))),
              ]),
            ),
        ]);
      }
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _blueBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFBFDBFE)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [
          Icon(Icons.auto_awesome, color: _blue, size: 20),
          SizedBox(width: 8),
          Text('Analyse IA', style: TextStyle(fontWeight: FontWeight.w700, color: _blue)),
        ]),
        const SizedBox(height: 8),
        ...children,
      ]),
    );
  }

  Widget _chip(IconData icon, String label) => Chip(
        avatar: Icon(icon, size: 16),
        label: Text(label, style: const TextStyle(fontSize: 12.5)),
        visualDensity: VisualDensity.compact,
        backgroundColor: Colors.white,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      );
}

class _Line extends StatelessWidget {
  const _Line({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 18, color: SafeLensColors.muted),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 13.5))),
      ]);
}

class _Retry extends StatelessWidget {
  const _Retry({required this.text, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _Line(icon: Icons.info_outline, text: text),
        if (onRetry != null)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: const Key('ai-retry'),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Réessayer'),
            ),
          ),
      ]);
}

class _Title extends StatelessWidget {
  const _Title(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
      );
}
