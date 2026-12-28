import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/features/incidents/incident.dart';
import 'package:safelens_mobile/features/incidents/widgets/fill_panel.dart';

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

Widget host(FillPanel panel) => MaterialApp(theme: SafeLensTheme.light, home: Scaffold(body: SingleChildScrollView(child: panel)));

void main() {
  testWidgets('takes no room before anything is added', (t) async {
    await t.pumpWidget(host(const FillPanel(busy: false, error: null, draft: null, answers: {})));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('says the report is being prepared, without steps', (t) async {
    await t.pumpWidget(host(const FillPanel(busy: true, error: null, draft: null, answers: {})));
    await t.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('fill-busy')), findsOneWidget);
    expect(find.byType(Text), findsOneWidget);
  });

  testWidgets('keeps the questions and the actions, not the reasoning', (t) async {
    final answers = {'Y a-t-il des blessés ?': TextEditingController()};
    await t.pumpWidget(host(FillPanel(busy: false, error: null, draft: ready(), answers: answers)));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Vérifiez les champs avant d’envoyer.'), findsOneWidget);
    expect(find.text('Alerter l’équipe incendie'), findsOneWidget);
    expect(find.textContaining('Flammes'), findsNothing);
    expect(find.text('Propagation'), findsNothing);
    expect(find.textContaining('hydrocarbures'), findsNothing);
    await t.enterText(find.byKey(const Key('answer-0')), 'Non');
    expect(answers['Y a-t-il des blessés ?']!.text, 'Non');
  });

  testWidgets('offers a retry, and hides technical messages of the server', (t) async {
    var retried = false;
    await t.pumpWidget(host(FillPanel(
      busy: false, error: null, answers: const {}, onRetry: () => retried = true,
      draft: AiDraft.fromJson({'status': 'unavailable', 'error': 'Service IA non configuré (AI_SERVICE_URL)'}),
    )));
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('IA'), findsNothing);
    expect(find.text('Remplissez le formulaire : il sera envoyé normalement.'), findsOneWidget);
    await t.tap(find.byKey(const Key('fill-retry')));
    expect(retried, isTrue);
  });

  testWidgets('keeps a useful message', (t) async {
    await t.pumpWidget(host(FillPanel(busy: false, error: null, answers: const {}, draft: AiDraft.fromJson({'status': 'unavailable', 'error': 'Ajoutez une note vocale.'}))));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Ajoutez une note vocale.'), findsOneWidget);
  });

  testWidgets('lists the fields the note did not cover', (t) async {
    await t.pumpWidget(host(FillPanel(busy: false, error: null, draft: ready(), answers: const {}, toComplete: const ['Lieu', 'Site'])));
    await t.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('to-complete')), findsOneWidget);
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
