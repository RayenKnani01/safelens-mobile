import '../../core/api_client.dart';
import '../../core/i18n.dart';

enum Answer { ok, nok, na }

class ChecklistItem {
  const ChecklistItem({required this.key, required this.text, required this.severity});
  final String key;
  final String text;
  final String severity;

  factory ChecklistItem.fromJson(Map<String, dynamic> j) =>
      ChecklistItem(key: j['key'] as String, text: j['text'] as String, severity: j['severity'] as String? ?? 'medium');
}

class Inspection {
  Inspection({
    required this.id,
    required this.title,
    required this.items,
    required this.siteName,
    required this.dueDate,
    required this.done,
    required this.overdue,
    required this.answers,
    required this.score,
    required this.nonConformities,
    required this.incidentIds,
    required this.canComplete,
    this.note = '',
  });

  final String id;
  final String title;
  final List<ChecklistItem> items;
  final String? siteName;
  final DateTime dueDate;
  final bool done;
  final bool overdue;
  final Map<String, ({Answer value, String comment})> answers;
  final int? score;
  final int nonConformities;
  final List<String> incidentIds;
  final bool canComplete;
  final String note;

  factory Inspection.fromJson(Map<String, dynamic> j) => Inspection(
        id: j['id'] as String,
        title: j['title'] as String? ?? '',
        items: ((j['items'] as List?) ?? const []).map((x) => ChecklistItem.fromJson(x as Map<String, dynamic>)).toList(),
        siteName: j['siteName'] as String?,
        dueDate: DateTime.parse(j['dueDate'] as String).toLocal(),
        done: j['status'] == 'done',
        overdue: j['overdue'] as bool? ?? false,
        answers: {
          for (final a in (j['answers'] as List? ?? const []).cast<Map<String, dynamic>>())
            a['key'] as String: (value: Answer.values.byName(a['value'] as String), comment: a['comment'] as String? ?? ''),
        },
        score: (j['score'] as num?)?.toInt(),
        nonConformities: (j['nonConformities'] as num?)?.toInt() ?? 0,
        incidentIds: ((j['incidentIds'] as List?) ?? const []).cast<String>(),
        canComplete: j['canComplete'] as bool? ?? false,
        note: j['note'] as String? ?? '',
      );
}

String answerLabel(Answer a) => switch (a) { Answer.ok => tr('Conforme'), Answer.nok => tr('Non conforme'), Answer.na => tr('N/A') };

class InspectionsRepository {
  InspectionsRepository(this.api);
  final ApiClient api;

  Future<List<Inspection>> mine() async =>
      (await api.getList('/inspections?scope=mine')).map((j) => Inspection.fromJson(j as Map<String, dynamic>)).toList();

  Future<Inspection> get(String id) async => Inspection.fromJson(await api.get('/inspections/$id'));

  Future<Inspection> complete(String id, Map<String, ({Answer value, String comment})> answers, String note) async =>
      Inspection.fromJson(await api.post('/inspections/$id/complete', {
        'answers': [
          for (final e in answers.entries)
            {'key': e.key, 'value': e.value.value.name, if (e.value.comment.trim().isNotEmpty) 'comment': e.value.comment.trim()},
        ],
        if (note.trim().isNotEmpty) 'note': note.trim(),
      }));
}
