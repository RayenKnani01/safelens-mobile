import 'package:flutter/material.dart';
import '../../../core/icons.dart';

import '../../../core/theme.dart';

import '../incident.dart';

/// Pastille de statut : point coloré + libellé sur fond doux.
class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});

  final IncidentStatus status;

  @override
  Widget build(BuildContext context) => _Pill(
        background: status.softColor,
        color: status.color,
        leading: Container(width: 7, height: 7, decoration: BoxDecoration(color: status.color, shape: BoxShape.circle)),
        label: status.label,
      );
}

/// Pastille de gravité.
class SeverityChip extends StatelessWidget {
  const SeverityChip(this.severity, {super.key});

  final Severity severity;

  @override
  Widget build(BuildContext context) => _Pill(
        background: severity.softColor,
        color: severity.color,
        leading: AppIcon(Icons.warning_amber_rounded, size: 14, color: severity.color),
        label: severity.label,
      );
}

/// Ancien nom, gardé pour compatibilité.
class SeverityDot extends SeverityChip {
  const SeverityDot(super.severity, {super.key});
}

class _Pill extends StatelessWidget {
  const _Pill({required this.background, required this.color, required this.leading, required this.label});

  final Color background;
  final Color color;
  final Widget leading;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(9, 4, 11, 4),
        decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          leading,
          const SizedBox(width: 5),
          Text(label, style: TextStyle(color: SafeLensColors.readable(color, on: background), fontSize: 12, fontWeight: FontWeight.w700)),
        ]),
      );
}
