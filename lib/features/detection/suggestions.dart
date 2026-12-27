import '../../core/i18n.dart';
import '../incidents/incident.dart';
import 'on_device_detector.dart';
import 'yolo_postprocess.dart' show sureFrom;

/// Libellés des objets détectés.
String detectionLabel(String label) => switch (label) {
      'person' => tr('Personne'),
      'helmet' => tr('Casque'),
      'no_helmet' => tr('Sans casque'),
      'vest' => tr('Gilet'),
      'no_vest' => tr('Sans gilet'),
      'fire' => tr('Flammes'),
      'smoke' => tr('Fumée'),
      'spill' => tr('Déversement'),
      _ => label,
    };

/// Un objet détecté est-il un danger (pas un équipement porté) ?
bool isHazard(String label) => const {'no_helmet', 'no_vest', 'fire', 'smoke', 'spill'}.contains(label);

/// Ce que montrent les photos. Une fuite incertaine compte si rien d'autre n'explique la photo ;
/// à côté d'un danger certain (agent sans casque, feu), elle ne doit pas décider du type du rapport.
Set<String> labelsSeen(Iterable<Detection> detections) {
  final seen = {for (final d in detections) d.label};
  final sureLeak = detections.any((d) => d.label == 'spill' && d.confidence >= sureFrom);
  if (!sureLeak && seen.any((l) => l != 'spill' && isHazard(l))) seen.remove('spill');
  return seen;
}

/// Champs pré-remplis hors ligne à partir de ce que le téléphone a vu (le serveur les affinera ensuite).
({IncidentType type, Severity severity, String title})? guessFromDetections(Set<String> seen) {
  if (seen.contains('fire')) return (type: IncidentType.fire, severity: Severity.high, title: tr('Départ de feu repéré'));
  if (seen.contains('smoke')) return (type: IncidentType.smoke, severity: Severity.medium, title: tr('Fumée repérée'));
  if (seen.contains('spill')) return (type: IncidentType.spill, severity: Severity.medium, title: tr('Déversement repéré'));
  if (seen.contains('no_helmet')) return (type: IncidentType.ppe, severity: Severity.medium, title: tr('Agent sans casque'));
  if (seen.contains('no_vest')) return (type: IncidentType.ppe, severity: Severity.low, title: tr('Agent sans gilet'));
  return null;
}

/// Description factuelle de ce que le téléphone a vu, par exemple « Constaté sur les photos : sans casque (2). »
String describeDetections(Iterable<Detection> detections) {
  final counts = <String, int>{};
  for (final d in detections) {
    if (isHazard(d.label)) counts[d.label] = (counts[d.label] ?? 0) + 1;
  }
  if (counts.isEmpty) return '';
  final parts = [for (final e in counts.entries) '${detectionLabel(e.key).toLowerCase()} (${e.value})'];
  return tr('Constaté sur les photos : {0}. À compléter.', [parts.join(', ')]);
}
