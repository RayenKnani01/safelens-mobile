import 'package:flutter/material.dart';

import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';

/// Langue de l'application et mode gants (profil).
class SettingsCards extends StatelessWidget {
  const SettingsCards({super.key, this.onLanguage});

  /// Prévient le serveur, qui écrit ses e-mails dans la même langue.
  final ValueChanged<AppLang>? onLanguage;

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings.instance;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => Column(children: [
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const SoftIcon(Icons.translate_rounded, color: SafeLensColors.sky, background: SafeLensColors.softSky),
              const SizedBox(width: 12),
              Expanded(child: Text(tr('Langue de l’application'), style: const TextStyle(fontWeight: FontWeight.w700))),
            ]),
            const SizedBox(height: 12),
            LanguagePicker(key: const Key('language-picker'), value: settings.lang, onChanged: (l) {
              settings.setLang(l);
              onLanguage?.call(l);
            }),
          ]),
        ),
        const SizedBox(height: 12),
        AppCard(
          child: SwitchListTile(
            key: const Key('gloves-mode'),
            contentPadding: EdgeInsets.zero,
            value: settings.gloves,
            onChanged: settings.setGloves,
            secondary: const SoftIcon(Icons.back_hand_outlined, color: SafeLensColors.orange, background: SafeLensColors.softOrange),
            title: Text(tr('Mode gants'), style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(tr('Boutons et textes plus grands, contraste renforcé')),
          ),
        ),
      ]),
    );
  }
}

/// Choix de la langue (français, arabe, anglais).
class LanguagePicker extends StatelessWidget {
  const LanguagePicker({super.key, required this.value, required this.onChanged, this.compact = false});

  final AppLang value;
  final ValueChanged<AppLang> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: SegmentedButton<AppLang>(
          showSelectedIcon: false,
          segments: [
            for (final l in AppLang.values)
              ButtonSegment(value: l, label: Text(compact ? l.name.toUpperCase() : l.label)),
          ],
          selected: {value},
          onSelectionChanged: (s) => onChanged(s.first),
        ),
      );
}
