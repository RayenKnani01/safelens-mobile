import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/i18n.dart';
import '../../core/theme.dart';
import 'site.dart';

/// Choix facultatif d'une zone : un seul appui, avec des gants aussi. Toucher la zone choisie l'enlève.
class ZoneChips extends StatelessWidget {
  const ZoneChips({super.key, required this.zones, required this.value, required this.onChanged, this.title = true});

  final List<SiteZone> zones;
  final String? value;
  final ValueChanged<String?>? onChanged;
  final bool title;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (title) ...[
          Text(tr('Dans quelle zone ? (facultatif)'), style: TextStyle(color: SafeLensColors.muted, fontSize: 13.5)),
          const SizedBox(height: 6),
        ],
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final z in zones)
            ChoiceChip(
              key: Key('zone-${z.id}'),
              label: Text(z.name),
              selected: z.id == value,
              showCheckmark: false,
              onSelected: onChanged == null
                  ? null
                  : (on) {
                      HapticFeedback.selectionClick();
                      onChanged!(on ? z.id : null);
                    },
            ),
        ]),
      ]);
}
