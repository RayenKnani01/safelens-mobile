import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../incidents/incident.dart';
import 'on_device_detector.dart';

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

/// Proposition hors ligne à partir de ce que le téléphone a vu (le serveur l'affinera ensuite).
({IncidentType type, Severity severity, String title})? guessFromDetections(Set<String> seen) {
  if (seen.contains('fire')) return (type: IncidentType.fire, severity: Severity.high, title: tr('Départ de feu repéré'));
  if (seen.contains('smoke')) return (type: IncidentType.smoke, severity: Severity.medium, title: tr('Fumée repérée'));
  if (seen.contains('spill')) return (type: IncidentType.spill, severity: Severity.medium, title: tr('Déversement repéré'));
  if (seen.contains('no_helmet')) return (type: IncidentType.ppe, severity: Severity.medium, title: tr('Agent sans casque'));
  if (seen.contains('no_vest')) return (type: IncidentType.ppe, severity: Severity.low, title: tr('Agent sans gilet'));
  return null;
}

/// Description factuelle de ce que le téléphone a vu, par exemple « Repéré sur les photos : sans casque (2), flammes (1). »
String describeDetections(Iterable<Detection> detections) {
  final counts = <String, int>{};
  for (final d in detections) {
    if (isHazard(d.label)) counts[d.label] = (counts[d.label] ?? 0) + 1;
  }
  if (counts.isEmpty) return '';
  final parts = [for (final e in counts.entries) '${detectionLabel(e.key).toLowerCase()} (${e.value})'];
  return tr('Repéré sur les photos sans réseau : {0}. À compléter par l’inspecteur.', [parts.join(', ')]);
}

Color detectionColor(String label) => isHazard(label)
    ? SafeLensColors.red
    : label == 'person'
        ? SafeLensColors.sky
        : SafeLensColors.teal;

/// Photo en grand avec les cadres de ce que le téléphone a repéré.
Future<void> showDetections(BuildContext context, String path, DeviceResult r) => showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(14),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AspectRatio(
            aspectRatio: r.width / r.height,
            child: Stack(fit: StackFit.expand, children: [
              Image.file(File(path), fit: BoxFit.fill),
              CustomPaint(key: const Key('detection-boxes'), painter: _BoxesPainter(r.detections)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              r.detections.isEmpty ? tr('Rien de repéré sur cette photo.') : tr('Repéré sur le téléphone, sans réseau'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final d in r.detections)
                Chip(
                  label: Text('${detectionLabel(d.label)} ${(d.confidence * 100).round()} %'),
                  backgroundColor: detectionColor(d.label).withValues(alpha: 0.12),
                  labelStyle: TextStyle(color: SafeLensColors.readable(detectionColor(d.label)), fontWeight: FontWeight.w700),
                ),
            ]),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Fermer'))),
        ]),
      ),
    );

class _BoxesPainter extends CustomPainter {
  _BoxesPainter(this.detections);

  final List<Detection> detections;

  @override
  void paint(Canvas canvas, Size size) {
    for (final d in detections) {
      final c = detectionColor(d.label);
      final rect = Rect.fromLTWH(d.left * size.width, d.top * size.height, d.width * size.width, d.height * size.height);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(6)),
          Paint()
            ..color = c
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3);
      final tp = TextPainter(
        text: TextSpan(
            text: ' ${detectionLabel(d.label)} ',
            style: TextStyle(color: Colors.white, backgroundColor: c, fontSize: 12, fontWeight: FontWeight.w700)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(rect.left, (rect.top - tp.height).clamp(0, size.height)));
    }
  }

  @override
  bool shouldRepaint(_BoxesPainter old) => old.detections != detections;
}
