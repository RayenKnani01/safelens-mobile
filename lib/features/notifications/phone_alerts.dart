import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api_client.dart';
import '../../core/adaptive.dart';
import '../../core/device.dart';
import '../../core/i18n.dart';
import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../auth/auth_widgets.dart' show FormRunner, FormError;
import 'app_notification.dart';

/// Compare chaque liste reçue à la précédente pour ne signaler que les nouveautés.
class AlertWatcher {
  Set<String>? _known;

  /// Notifications arrivées depuis le dernier appel, non lues. La première liste sert de point de départ.
  List<AppNotification> fresh(List<AppNotification> items) {
    final before = _known;
    _known = {for (final n in items) n.id, ...?before};
    return before == null ? const [] : [for (final n in items) if (!n.read && !before.contains(n.id)) n];
  }
}

/// Alertes quand DerrickSafe est fermé. Apple réserve ses propres notifications aux comptes payants : le serveur
/// passe par ntfy, une application gratuite, avec un canal au nom secret propre à chacun.
class PhoneAlertsScreen extends StatefulWidget {
  const PhoneAlertsScreen({super.key, required this.api});

  final ApiClient api;

  @override
  State<PhoneAlertsScreen> createState() => _PhoneAlertsScreenState();
}

class _PhoneAlertsScreenState extends State<PhoneAlertsScreen> with FormRunner {
  bool _loaded = false, _available = false, _enabled = false, _copied = false;
  String? _topic;
  bool? _sent;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _read(Map<String, dynamic> r) {
    _loaded = true;
    _available = r['available'] == true;
    _enabled = r['enabled'] == true;
    _topic = r['topic'] as String?;
  }

  Future<void> _load() => run(() async => _read(await widget.api.get('/notifications/phone')));

  Future<void> _toggle(bool on) => run(() async {
        if (on) Device.alertsAllowed().ignore(); // pour les bannières de DerrickSafe, application ouverte
        _read(await widget.api.post('/notifications/phone', {'enabled': on}));
        _sent = null;
        _copied = false;
      });

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _topic!));
    HapticFeedback.selectionClick();
    if (mounted) setState(() => _copied = true);
  }

  Future<void> _test() => run(() async => _sent = (await widget.api.post('/notifications/phone/test', null))['sent'] == true);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Alertes sur le téléphone'))),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
          Text(tr('DerrickSafe vous prévient quand il est ouvert. Pour être prévenu quand il est fermé, il passe par ntfy, une application gratuite.'),
              style: TextStyle(color: SafeLensColors.muted, height: 1.4)),
          const SizedBox(height: 18),
          if (!_loaded && busy) const Center(child: Padding(padding: EdgeInsets.all(24), child: Spinner(size: 32))),
          if (_loaded && !_available) AppCard(child: Text(tr('Les alertes ne sont pas activées sur ce serveur.'))),
          if (_loaded && _available) ...[
            AppGroup(inset: 14, children: [
              AppRow(
                title: tr('Me prévenir quand DerrickSafe est fermé'),
                trailing: Switch.adaptive(key: const Key('phone-alerts'), value: _enabled, onChanged: busy ? null : _toggle),
              ),
            ]),
            if (_enabled && _topic != null) ...[
              const SizedBox(height: 26),
              _step(1, tr('Installez ntfy'), action: tr(isIos ? 'Ouvrir l’App Store' : 'Ouvrir le Play Store'), onAction: () => Device.openLink(isIos ? _appStore : _playStore)),
              _step(2, tr('Copiez votre canal'),
                  text: tr('Gardez-le pour vous : qui le connaît reçoit vos alertes.'), code: _topic, action: _copied ? tr('Copié') : tr('Copier'), onAction: _copy),
              _step(3, tr('Dans ntfy, touchez « + », collez le canal, puis validez'), text: tr('Acceptez les notifications quand ntfy le demande.')),
              _step(4, tr('Faites un essai'), action: tr('Envoyer une alerte'), onAction: busy ? null : _test, actionKey: const Key('test-alert')),
              if (_sent != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 44),
                  child: Text(
                    _sent! ? tr('Alerte envoyée : elle arrive dans ntfy.') : tr('L’alerte n’est pas partie. Le serveur a-t-il Internet ?'),
                    style: TextStyle(color: SafeLensColors.readable(_sent! ? SafeLensColors.teal : SafeLensColors.red, on: SafeLensColors.background), fontWeight: FontWeight.w600),
                  ),
                ),
              const SizedBox(height: 14),
              Text(tr('Ces alertes ne contiennent ni nom, ni lieu, ni détail : ouvrez DerrickSafe pour lire la suite.'), style: TextStyle(color: SafeLensColors.muted, fontSize: 13, height: 1.4)),
            ],
          ],
          FormError(error),
          if (error != null && !_loaded) TextButton(onPressed: _load, child: Text(tr('Réessayer'))),
        ]),
      );

  static const _appStore = 'https://apps.apple.com/app/ntfy/id1625396347';
  static const _playStore = 'https://play.google.com/store/apps/details?id=io.heckel.ntfy';

  Widget _step(int n, String title, {String? text, String? code, String? action, VoidCallback? onAction, Key? actionKey}) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: SafeLensColors.softOrange, shape: BoxShape.circle),
            child: Text('$n', style: TextStyle(color: SafeLensColors.readable(SafeLensColors.orange, on: SafeLensColors.softOrange), fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.only(top: 4), child: Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16))),
              if (text != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text(text, style: TextStyle(color: SafeLensColors.muted, height: 1.35))),
              if (code != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: SelectableText(code, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                ),
              if (action != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton.icon(
                    key: actionKey,
                    onPressed: onAction,
                    icon: AppIcon(code != null ? (_copied ? Icons.check_rounded : Icons.content_copy_rounded) : (actionKey != null ? Icons.notifications_rounded : Icons.open_in_new_rounded), size: 18),
                    label: Text(action),
                  ),
                ),
            ]),
          ),
        ]),
      );
}
