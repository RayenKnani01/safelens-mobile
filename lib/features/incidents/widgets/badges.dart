import 'package:flutter/material.dart';

import '../incident.dart';

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});

  final IncidentStatus status;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: status.color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(999)),
        child: Text(status.label, style: TextStyle(color: status.color, fontSize: 12, fontWeight: FontWeight.w700)),
      );
}

class SeverityDot extends StatelessWidget {
  const SeverityDot(this.severity, {super.key});

  final Severity severity;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: severity.color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(severity.label, style: TextStyle(fontSize: 13, color: severity.color, fontWeight: FontWeight.w600)),
      ]);
}
