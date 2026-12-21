import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/features/incidents/incident.dart';
import 'package:safelens_mobile/features/incidents/incidents_repository.dart';
import 'package:safelens_mobile/features/incidents/widgets/ai_panel.dart';

AiDraft ready() => AiDraft.fromJson({
      'status': 'done',
      'detectionRan': true,
      'detections': [
        {'label': 'fire', 'confidence': 0.9},
        {'label': 'fire', 'confidence': 0.8},
      ],
      'proposal': {
        'title': 'Feu sur la torchère',
        'description': 'Flammes visibles.',
        'type': 'fire',
        'hazards': ['Propagation'],
        'actions': ['Alerter l’équipe incendie'],
        'questions': ['Y a-t-il des blessés ?'],
        'risk_justification': 'Feu actif près d’hydrocarbures.',
      },
      'suggestedSeverity': 'critical',
      'riskReason': 'Probabilité 4 × conséquence 5 = 20',
      'analyzedMedia': ['p1'],
    });

Future<void> settle(WidgetTester t) => t.pump(const Duration(seconds: 1));

Widget host(AiPanel panel) => MaterialApp(theme: SafeLensTheme.light, home: Scaffold(body: SingleChildScrollView(child: panel)));

void main() {
  testWidgets('invites to add a photo or a note before anything is analysed', (t) async {
    await t.pumpWidget(host(const AiPanel(hasMedia: false, analyzing: false, step: null, error: null, draft: null, answers: {})));
    await settle(t);
    expect(find.textContaining('Ajoutez une photo ou une note vocale'), findsOneWidget);
  });

  testWidgets('shows progress while the AI works', (t) async {
    await t.pumpWidget(host(const AiPanel(
        hasMedia: true, analyzing: true, step: SubmitStep.transcribing, error: null, draft: null, answers: {})));
    await settle(t);
    expect(find.text('Transcription de la note…'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });

  testWidgets('shows hazards, the reason for the severity, questions and actions', (t) async {
    final answers = {'Y a-t-il des blessés ?': TextEditingController()};
    await t.pumpWidget(host(AiPanel(hasMedia: true, analyzing: false, step: null, error: null, draft: ready(), answers: answers)));
    await settle(t);
    expect(find.byKey(const Key('ai-ready')), findsOneWidget);
    expect(find.text('Flammes ×2'), findsOneWidget);
    expect(find.text('Propagation'), findsOneWidget);
    expect(find.text('Feu actif près d’hydrocarbures.'), findsOneWidget);
    expect(find.text('Alerter l’équipe incendie'), findsOneWidget);
    await t.enterText(find.byKey(const Key('ai-answer-0')), 'Non');
    expect(answers['Y a-t-il des blessés ?']!.text, 'Non');
  });

  testWidgets('offers a retry when the AI is unavailable', (t) async {
    var retried = false;
    await t.pumpWidget(host(AiPanel(
      hasMedia: true, analyzing: false, step: null, error: null,
      draft: AiDraft.fromJson({'status': 'unavailable'}), answers: const {}, onRetry: () => retried = true,
    )));
    await settle(t);
    expect(find.textContaining('IA indisponible'), findsOneWidget);
    await t.tap(find.byKey(const Key('ai-retry')));
    expect(retried, isTrue);
  });

  testWidgets('explains when there is nothing for the AI to work with', (t) async {
    await t.pumpWidget(host(AiPanel(
      hasMedia: true, analyzing: false, step: null, error: null, answers: const {},
      draft: AiDraft.fromJson({'status': 'unavailable', 'error': 'Ajoutez une note vocale.'}),
    )));
    await settle(t);
    expect(find.text('Ajoutez une note vocale.'), findsOneWidget);
  });

  testWidgets('lists the fields the note did not cover', (t) async {
    await t.pumpWidget(host(AiPanel(
      hasMedia: true, analyzing: false, step: null, error: null,
      draft: ready(), answers: const {}, toComplete: const ['Lieu', 'Site'],
    )));
    await t.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('ai-to-complete')), findsOneWidget);
    expect(find.textContaining('Lieu, Site'), findsOneWidget);
  });

  test('reads the place, the missing fields and the recognised site', () {
    final d = AiDraft.fromJson({
      'status': 'ready',
      'proposal': {'place': 'Derrick 2'},
      'missingFields': ['type', 'site'],
      'suggestedSiteId': 's1',
      'suggestedSiteName': 'Champ d’El Borma',
    });
    expect(d.place, 'Derrick 2');
    expect(d.missingFields, ['type', 'site']);
    expect(d.suggestedSiteName, 'Champ d’El Borma');
  });
}
