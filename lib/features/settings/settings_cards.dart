import 'package:flutter/material.dart';

import '../../core/adaptive.dart';
import '../../core/api_client.dart';
import '../../core/i18n.dart';
import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../notifications/phone_alerts.dart';
import '../offline/offline_screen.dart';

String lookLabel(AppLook l) => switch (l) { AppLook.system => tr('Automatique'), AppLook.light => tr('Clair'), AppLook.dark => tr('Sombre') };

/// Langue, apparence, mode gants et alertes (profil).
class SettingsCards extends StatelessWidget {
  const SettingsCards({super.key, this.onLanguage, this.api});

  /// Prévient le serveur, qui écrit ses e-mails dans la même langue.
  final ValueChanged<AppLang>? onLanguage;

  /// Sans lui, la ligne « Alertes » n'est pas montrée.
  final ApiClient? api;

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings.instance;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final language = LanguagePicker(
          key: const Key('language-picker'),
          value: settings.lang,
          onChanged: (l) {
            settings.setLang(l);
            onLanguage?.call(l);
          },
        );
        final look = AppSegmented<AppLook>(
          key: const Key('look-picker'),
          segments: {for (final l in AppLook.values) l: lookLabel(l)},
          value: settings.look,
          onChanged: settings.setLook,
        );
        void openOffline() => Navigator.push(context, appRoute<void>((_) => OfflineScreen(api: api!)));
        void openAlerts() => Navigator.push(context, appRoute<void>((_) => PhoneAlertsScreen(api: api!)));

        if (isIos) {
          return AppGroup(children: [
            _picker(Icons.translate_rounded, const Color(0xFF1784E0), tr('Langue de l’application'), language),
            _picker(Icons.dark_mode_outlined, const Color(0xFF5856D6), tr('Apparence'), look),
            if (api != null)
              AppRow(key: const Key('phone-alerts-row'), icon: Icons.notifications_rounded, color: const Color(0xFFD92D45), title: tr('Alertes sur le téléphone'), onTap: openAlerts),
            if (api != null)
              AppRow(key: const Key('offline-row'), icon: Icons.wifi_off_rounded, color: const Color(0xFF34A853), title: tr('Mode hors ligne'), onTap: openOffline),
            AppRow(
              icon: Icons.back_hand_rounded,
              color: SafeLensColors.action,
              title: tr('Mode gants'),
              subtitle: tr('Boutons et textes plus grands, contraste renforcé'),
              trailing: Switch.adaptive(key: const Key('gloves-mode'), value: settings.gloves, onChanged: settings.setGloves),
            ),
          ]);
        }
        Widget card(IconData icon, Color color, Color soft, String title, Widget child) => AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  SoftIcon(icon, color: color, background: soft),
                  const SizedBox(width: 12),
                  Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700))),
                ]),
                const SizedBox(height: 12),
                child,
              ]),
            );
        return Column(children: [
          card(Icons.translate_rounded, SafeLensColors.sky, SafeLensColors.softSky, tr('Langue de l’application'), language),
          const SizedBox(height: 12),
          card(Icons.dark_mode_outlined, SafeLensColors.violet, SafeLensColors.softViolet, tr('Apparence'), look),
          const SizedBox(height: 12),
          if (api != null)
            for (final (key, icon, color, soft, title, open) in [
              ('phone-alerts-row', Icons.notifications_none_rounded, SafeLensColors.red, SafeLensColors.softRed, tr('Alertes sur le téléphone'), openAlerts),
              ('offline-row', Icons.wifi_off_rounded, SafeLensColors.teal, SafeLensColors.softTeal, tr('Mode hors ligne'), openOffline),
            ]) ...[
              AppCard(
                key: Key(key),
                onTap: open,
                child: Row(children: [
                  SoftIcon(icon, color: color, background: soft),
                  const SizedBox(width: 12),
                  Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700))),
                  AppIcon(Icons.chevron_right_rounded, color: SafeLensColors.muted),
                ]),
              ),
              const SizedBox(height: 12),
            ],
          AppCard(
            child: SwitchListTile(
              key: const Key('gloves-mode'),
              contentPadding: EdgeInsets.zero,
              value: settings.gloves,
              onChanged: settings.setGloves,
              secondary: SoftIcon(Icons.back_hand_outlined, color: SafeLensColors.orange, background: SafeLensColors.softOrange),
              title: Text(tr('Mode gants'), style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(tr('Boutons et textes plus grands, contraste renforcé')),
            ),
          ),
        ]);
      },
    );
  }

  Widget _picker(IconData icon, Color color, String title, Widget child) => Column(children: [
        AppRow(icon: icon, color: color, title: title),
        Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 14), child: child),
      ]);
}

/// Choix de la langue (français, arabe, anglais).
class LanguagePicker extends StatelessWidget {
  const LanguagePicker({super.key, required this.value, required this.onChanged, this.compact = false});

  final AppLang value;
  final ValueChanged<AppLang> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) => AppSegmented<AppLang>(
        segments: {for (final l in AppLang.values) l: compact ? l.name.toUpperCase() : l.label},
        value: value,
        onChanged: onChanged,
      );
}
