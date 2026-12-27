import 'package:flutter/material.dart';

import '../../../core/adaptive.dart';
import '../../../core/i18n.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../../core/ui.dart';
import '../incident.dart';

/// État du remplissage du rapport : attente, champs à compléter, questions, actions immédiates.
/// Ne prend aucune place tant qu'il n'y a rien à dire.
class FillPanel extends StatelessWidget {
  const FillPanel({super.key, required this.busy, required this.error, required this.draft, required this.answers, this.toComplete = const [], this.onRetry, this.hint});

  final bool busy;
  final String? error;
  final AiDraft? draft;
  final Map<String, TextEditingController> answers;

  /// Champs que la note n'a pas permis de remplir (libellés), encore vides.
  final List<String> toComplete;
  final VoidCallback? onRetry;

  /// Sans réseau : ce que l'inspecteur doit savoir, à la place d'une erreur.
  final String? hint;

  String? get _problem {
    final d = draft;
    if (busy) return null;
    if (hint != null) return hint;
    if (error != null) return tr('Remplissage impossible : {0}', [error]);
    if (d == null || d.isReady || d.status == 'pending') return null;
    // Un message technique du serveur n'aide pas l'inspecteur.
    final e = d.error;
    if (e != null && !RegExp(r'\bIA\b|SERVICE').hasMatch(e)) return e;
    return tr('Remplissez le formulaire : il sera envoyé normalement.');
  }

  @override
  Widget build(BuildContext context) {
    final d = draft;
    final problem = _problem;
    final ready = d != null && d.isReady;
    final questions = ready ? d.questions : const <String>[];
    final actions = ready ? d.actions : const <String>[];
    final blocks = <Widget>[
      if (busy)
        Row(key: const Key('fill-busy'), children: [
          const Spinner(),
          const SizedBox(width: 12),
          Expanded(child: Text(tr('Préparation du rapport… Vous pouvez continuer à remplir.'), style: TextStyle(color: SafeLensColors.muted))),
        ]),
      if (problem != null)
        Row(children: [
          AppIcon(Icons.info_outline_rounded, size: 20, color: SafeLensColors.muted),
          const SizedBox(width: 10),
          Expanded(child: Text(problem)),
          if (onRetry != null) TextButton(key: const Key('fill-retry'), onPressed: onRetry, child: Text(tr('Réessayer'))),
        ]),
      if (ready && !busy && toComplete.isNotEmpty)
        Container(
          key: const Key('to-complete'),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: SafeLensColors.softAmber, borderRadius: BorderRadius.circular(12)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AppIcon(Icons.edit_note_rounded, size: 19, color: SafeLensColors.onAmber),
            const SizedBox(width: 10),
            Expanded(child: Text(tr('À compléter : {0}', [toComplete.join(', ')]), style: TextStyle(color: SafeLensColors.onAmber, fontWeight: FontWeight.w600))),
          ]),
        )
      else if (ready && !busy)
        Row(key: const Key('fill-ready'), children: [
          AppIcon(Icons.check_circle_outline_rounded, size: 20, color: SafeLensColors.readable(SafeLensColors.teal)),
          const SizedBox(width: 10),
          Expanded(child: Text(tr('Vérifiez les champs avant d’envoyer.'))),
        ]),
      if (questions.isNotEmpty)
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _title(tr('Précisions utiles')),
          for (final (i, q) in questions.indexed)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
              child: TextField(
                key: Key('answer-$i'),
                controller: answers[q],
                decoration: InputDecoration(labelText: q, floatingLabelBehavior: FloatingLabelBehavior.auto),
              ),
            ),
        ]),
      if (actions.isNotEmpty)
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _title(tr('Actions immédiates')),
          for (final a in actions)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('•  '), Expanded(child: Text(a))]),
            ),
        ]),
    ];
    return AnimatedSize(
      duration: const Duration(milliseconds: 250),
      alignment: Alignment.topCenter,
      child: blocks.isEmpty
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(bottom: 22),
              child: AppCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final (i, b) in blocks.indexed) ...[if (i > 0) const SizedBox(height: 14), b],
                ]),
              ),
            ),
    );
  }

  Widget _title(String t) => Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(t, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)));
}
