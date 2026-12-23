import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/core/api_client.dart';
import 'package:safelens_mobile/core/i18n.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/core/token_storage.dart';
import 'package:safelens_mobile/features/handovers/handovers_screen.dart';
import 'package:safelens_mobile/features/inspections/inspection.dart';
import 'package:safelens_mobile/features/inspections/inspections_screen.dart';
import 'package:safelens_mobile/features/notifications/app_notification.dart';

Map<String, dynamic> inspectionJson({String status = 'planned', List<Map<String, dynamic>> answers = const []}) => {
      'id': 'i1',
      'title': 'Port des EPI',
      'templateId': 't1',
      'items': [
        {'key': 'casque', 'text': 'Casque porté', 'severity': 'high'},
        {'key': 'gilet', 'text': 'Gilet haute visibilité', 'severity': 'medium'},
      ],
      'siteName': 'El Borma',
      'dueDate': '2026-12-22T00:00:00.000Z',
      'status': status,
      'overdue': false,
      'answers': answers,
      'score': status == 'done' ? 50 : null,
      'nonConformities': status == 'done' ? 1 : 0,
      'incidentIds': status == 'done' ? ['inc1'] : <String>[],
      'canComplete': status == 'planned',
    };

class FakePicker extends ImagePicker {
  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    final f = File('${Directory.systemTemp.path}/ecart-test.jpg')..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xE0, 0, 0]);
    return XFile(f.path);
  }
}

class FakeInspections extends InspectionsRepository {
  FakeInspections() : super(ApiClient(tokens: TokenStorage()));
  Map<String, ({Answer value, String comment})>? sent;
  final uploaded = <String>[];
  String? started;

  @override
  Future<List<Checklist>> checklists() async => [const Checklist(id: 't1', name: 'Port des EPI', items: 2)];

  @override
  Future<Inspection> start(String templateId) async {
    started = templateId;
    return Inspection.fromJson(inspectionJson()..['spontaneous'] = true);
  }

  @override
  Future<String> uploadPhoto(String inspectionId, String itemKey, String filePath) async {
    uploaded.add(itemKey);
    return '/inspections/$inspectionId/photos/p1';
  }

  @override
  Future<List<Inspection>> mine() async => [Inspection.fromJson(inspectionJson())];

  @override
  Future<Inspection> complete(String id, Map<String, ({Answer value, String comment})> answers, String note) async {
    sent = answers;
    return Inspection.fromJson(inspectionJson(status: 'done'));
  }
}

class FakeHandovers extends HandoversRepository {
  FakeHandovers() : super(ApiClient(tokens: TokenStorage()));
  final acked = <String>[];

  @override
  Future<List<Handover>> list() async => [
        Handover.fromJson({
          'id': 'h1', 'author': {'fullName': 'Ali Ben Salah'}, 'createdAt': '2026-12-21T06:00:00.000Z', 'status': 'ready',
          'summary': 'Poste calme, une fuite surveillée.', 'inProgress': ['Vanne V-12'], 'risks': ['Sol glissant'], 'toDo': [], 'acknowledged': false,
        }),
      ];

  @override
  Future<Handover> ack(String id) async {
    acked.add(id);
    final l = await list();
    return Handover.fromJson({
      'id': l.first.id, 'author': {'fullName': l.first.author}, 'createdAt': '2026-12-21T06:00:00.000Z', 'status': 'ready',
      'summary': l.first.summary, 'inProgress': l.first.inProgress, 'risks': l.first.risks, 'toDo': [], 'acknowledged': true,
    });
  }
}

Widget app(Widget home) => MaterialApp(theme: SafeLensTheme.light, home: home);

void main() {
  setUp(() => AppSettings.instance.reset());

  test('inspection JSON keeps answers and score', () {
    final i = Inspection.fromJson(inspectionJson(status: 'done', answers: [
      {'key': 'casque', 'value': 'nok', 'comment': 'Sans casque'},
      {'key': 'gilet', 'value': 'ok', 'comment': ''},
    ]));
    expect(i.done, isTrue);
    expect(i.answers['casque']!.value, Answer.nok);
    expect(i.answers['casque']!.comment, 'Sans casque');
    expect(i.score, 50);
  });

  test('new notification kinds carry their target', () {
    final n = AppNotification.fromJson({
      'id': 'n1', 'kind': 'inspection_assigned', 'title': 'Inspection', 'body': '', 'targetId': 'i1', 'read': false, 'createdAt': '2026-12-21T06:00:00.000Z',
    });
    expect(n.targetId, 'i1');
    expect(n.icon, Icons.checklist_rounded);
  });

  testWidgets('an inspection needs every answer and a comment for each non-conformity', (tester) async {
    final repo = FakeInspections();
    await tester.pumpWidget(app(InspectionsScreen(repository: repo, picker: FakePicker())));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('inspection-i1')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('send-inspection')));
    await tester.pump();
    expect(find.text('Répondez à tous les points.'), findsOneWidget);

    Future<void> answer(String key, String label) async {
      final f = find.descendant(of: find.byKey(Key('answer-$key')), matching: find.text(label));
      await tester.ensureVisible(f);
      await tester.tap(f);
      await tester.pump();
    }

    await answer('casque', 'Non conforme');
    await answer('gilet', 'Conforme');
    await tester.tap(find.byKey(const Key('send-inspection')));
    await tester.pump();
    expect(find.text('Décrivez chaque point non conforme.'), findsOneWidget);
    expect(repo.sent, isNull);

    await tester.ensureVisible(find.byKey(const Key('comment-casque')));
    await tester.enterText(find.byKey(const Key('comment-casque')), 'Deux sous-traitants sans casque');
    await tester.tap(find.byKey(const Key('send-inspection')));
    await tester.pump();
    expect(find.text('Ajoutez une photo pour chaque point non conforme.'), findsOneWidget);
    expect(repo.sent, isNull);

    await tester.ensureVisible(find.byKey(const Key('photo-casque')));
    await tester.tap(find.byKey(const Key('photo-casque')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Prendre une photo'));
    await tester.pumpAndSettle();
    expect(repo.uploaded, ['casque']);
    await tester.tap(find.byKey(const Key('send-inspection')));
    await tester.pumpAndSettle();
    expect(repo.sent!['casque']!.value, Answer.nok);
    expect(repo.sent!['casque']!.comment, 'Deux sous-traitants sans casque');
    expect(repo.sent!['gilet']!.value, Answer.ok);
  });

  testWidgets('an inspector starts an unplanned inspection from a checklist', (tester) async {
    final repo = FakeInspections();
    await tester.pumpWidget(app(InspectionsScreen(repository: repo, picker: FakePicker())));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('start-inspection')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('checklist-t1')));
    await tester.pumpAndSettle();
    expect(repo.started, 't1');
    expect(find.byKey(const Key('send-inspection')), findsOneWidget); // formulaire ouvert directement
  });

  testWidgets('a handover shows its summary and can be acknowledged', (tester) async {
    final repo = FakeHandovers();
    await tester.pumpWidget(app(HandoversScreen(repository: repo)));
    await tester.pumpAndSettle();
    expect(find.text('Poste calme, une fuite surveillée.'), findsOneWidget);
    expect(find.text('• Sol glissant'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ack-h1')));
    await tester.pumpAndSettle();
    expect(repo.acked, ['h1']);
    expect(find.text('✓ Lu'), findsOneWidget);
  });
}
