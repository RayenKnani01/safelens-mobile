import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../../core/i18n.dart';

import '../../../core/theme.dart';
import '../../detection/on_device_detector.dart';
import '../../detection/scan_effect.dart';
import '../incident.dart';
import '../incidents_repository.dart';

const _blue = SafeLensColors.violet;

/// Petit badge « IA » posé sur un champ rempli par l'IA (disparaît dès que l'inspecteur le modifie).
class AiBadge extends StatelessWidget {
  const AiBadge({super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Tooltip(
          message: tr('Proposé par l’IA : modifiable'),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(gradient: SafeLensGradients.ai, borderRadius: BorderRadius.circular(999)),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.auto_awesome, size: 12, color: Colors.white),
              SizedBox(width: 3),
              Text('IA', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11)),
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
    this.toComplete = const [],
    this.onRetry,
    this.photo,
    this.deviceResult,
  });

  final bool hasMedia;
  final bool analyzing;
  final SubmitStep? step;
  final String? error;
  final AiDraft? draft;
  final Map<String, TextEditingController> answers;

  /// Champs que la note n'a pas permis de remplir (libellés), encore vides.
  final List<String> toComplete;
  final VoidCallback? onRetry;

  /// Première photo et ce que le téléphone y a repéré, pour l'effet de balayage.
  final String? photo;
  final DeviceResult? deviceResult;

  String get _stepLabel => switch (step) {
        SubmitStep.uploadingPhotos => tr('Envoi des photos…'),
        SubmitStep.uploadingAudio => tr('Envoi de la note vocale…'),
        SubmitStep.transcribing => tr('Transcription de la note…'),
        SubmitStep.analyzing => tr('L’IA analyse vos photos et votre note…'),
        _ => tr('Préparation…'),
      };

  @override
  Widget build(BuildContext context) {
    final ai = draft;
    final children = <Widget>[];

    if (!hasMedia && ai == null) {
      children.add(_Line(
        icon: Icons.auto_awesome,
        text: tr('Ajoutez une photo ou une note vocale : l’IA proposera le titre, le type, la gravité et la description.'),
      ));
    } else if (analyzing) {
      children.addAll([
        AiScanPreview(photo: photo, result: deviceResult),
        const SizedBox(height: 12),
        _Line(icon: Icons.auto_awesome, text: _stepLabel, key: const Key('ai-progress')),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: const LinearProgressIndicator(minHeight: 5, color: _blue, backgroundColor: Colors.white),
        ),
        const SizedBox(height: 8),
        Text(tr('Vous pouvez continuer à remplir le formulaire.'), style: const TextStyle(color: SafeLensColors.muted, fontSize: 12.5)),
      ]);
    } else if (error != null) {
      children.add(_Retry(text: tr('Analyse impossible : {0}', [error]), onRetry: onRetry));
    } else if (ai != null && !ai.isReady && ai.status != 'pending') {
      children.add(_Retry(
        text: ai.status == 'unavailable'
            ? (ai.error ?? tr('IA indisponible pour le moment : remplissez le formulaire, il sera envoyé normalement.'))
            : tr('L’analyse n’a pas abouti : remplissez le formulaire, ou réessayez.'),
        onRetry: onRetry,
      ));
    }

    if (ai != null && ai.isReady && !analyzing) {
      children.add(_Line(
        key: const Key('ai-ready'),
        icon: Icons.check_circle_outline,
        text: tr('Les champs marqués « IA » ont été complétés : vérifiez-les et corrigez si besoin.'),
      ));
      if (toComplete.isNotEmpty) {
        children.add(Container(
          key: const Key('ai-to-complete'),
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: SafeLensColors.softAmber, borderRadius: BorderRadius.circular(14)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.edit_note_rounded, size: 18, color: Color(0xFF9A6200)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(tr('Pas dans votre note, à compléter : {0}', [toComplete.join(', ')]),
                  style: const TextStyle(color: Color(0xFF9A6200), fontWeight: FontWeight.w600, fontSize: 13)),
            ),
          ]),
        ));
      }
    }

    if (ai != null && ai.isReady) {
      final detected = ai.detectionSummary;
      if (detected.isNotEmpty || ai.hazards.isNotEmpty) {
        children.addAll([
          const SizedBox(height: 12),
          _Title(tr('Dangers repérés')),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final d in detected) _chip(Icons.center_focus_strong, d),
            for (final h in ai.hazards) _chip(Icons.warning_amber, h),
          ]),
        ]);
      }
      if (!ai.detectionRan) {
        children.add(Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(tr('Détection sur les photos pas encore disponible : proposition basée sur la note vocale.'),
              style: const TextStyle(color: SafeLensColors.muted, fontSize: 12.5)),
        ));
      }
      if (ai.riskJustification != null) {
        children.addAll([
          const SizedBox(height: 12),
          _Title(tr('Pourquoi cette gravité')),
          Text(ai.riskJustification!, style: const TextStyle(fontSize: 13.5)),
        ]);
      }
      if (ai.questions.isNotEmpty) {
        children.addAll([
          const SizedBox(height: 12),
          _Title(tr('Précisions demandées')),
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
          _Title(tr('Actions immédiates suggérées')),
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

    final iconBox = Container(
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(gradient: SafeLensGradients.ai, borderRadius: BorderRadius.circular(12)),
      child: const Icon(Icons.auto_awesome, color: Colors.white, size: 18),
    );
    final header = Row(children: [
      if (analyzing) iconBox.animate(onPlay: (c) => c.repeat()).shimmer(duration: 1100.ms, color: Colors.white70) else iconBox,
      const SizedBox(width: 10),
      Expanded(child: Text(tr('Analyse IA'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
      if (ai != null && ai.isReady && !analyzing)
        const Icon(Icons.check_circle_rounded, color: SafeLensColors.teal, size: 22)
            .animate()
            .scale(curve: Curves.easeOutBack, duration: 400.ms),
    ]);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 400),
      padding: const EdgeInsets.all(1.6),
      decoration: BoxDecoration(
        gradient: SafeLensGradients.ai,
        borderRadius: BorderRadius.circular(24),
        boxShadow: analyzing ? SafeLensShadows.glow(SafeLensColors.violet) : SafeLensShadows.card,
      ),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFFFBFAFF),
          borderRadius: BorderRadius.circular(22.4),
        ),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            header,
            const SizedBox(height: 12),
            ...children.animate(interval: 50.ms).fadeIn(duration: 300.ms).slideY(begin: 0.1),
          ]),
        ),
      ),
    );
  }

  Widget _chip(IconData icon, String label) => Container(
        padding: const EdgeInsets.fromLTRB(8, 5, 11, 5),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: SafeLensColors.line),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 15, color: SafeLensColors.orange),
          const SizedBox(width: 5),
          Flexible(child: Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
        ]),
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
              label: Text(tr('Réessayer')),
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
