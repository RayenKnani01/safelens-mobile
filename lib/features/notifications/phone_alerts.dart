import 'package:flutter/material.dart';

import '../../core/adaptive.dart';
import '../../core/api_client.dart';
import '../../core/device.dart';
import '../../core/i18n.dart';
import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../actions/actions_screen.dart' show formatDay;
import '../auth/auth_widgets.dart' show FormRunner, FormError;
import 'app_notification.dart';
import 'phone_link.dart';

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

class _Phone {
  _Phone.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        name = j['name'] as String? ?? '',
        linkedAt = DateTime.parse(j['linkedAt'] as String).toLocal(),
        gone = j['gone'] == true;

  final String id, name;
  final DateTime linkedAt;

  /// Icône supprimée ou alertes refusées : ce téléphone ne reçoit plus rien.
  final bool gone;
}

/// Alertes quand DerrickSafe est fermé, sans autre application : les étapes, puis les téléphones reliés et un essai.
class PhoneAlertsScreen extends StatefulWidget {
  const PhoneAlertsScreen({super.key, required this.api, this.state});

  final ApiClient api;

  /// État déjà connu : le téléphone vient d'être relié.
  final Map<String, dynamic>? state;

  @override
  State<PhoneAlertsScreen> createState() => _PhoneAlertsScreenState();
}

class _PhoneAlertsScreenState extends State<PhoneAlertsScreen> with FormRunner, WidgetsBindingObserver {
  late final _link = PhoneLink(widget.api);
  bool _loaded = false, _available = false;
  String _page = '', _key = '';
  List<_Phone> _phones = const [];
  String? _mine;
  bool? _sent;

  /// Ce téléphone reçoit-il les alertes ? Sinon, on montre les étapes.
  bool get _here => _phones.any((p) => p.id == _mine && !p.gone);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final known = widget.state;
    if (known != null) {
      _mine = known['device'] as String?;
      _read(known);
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Retour de la page « Alertes » ou des Réglages.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _loaded) _load();
  }

  void _read(Map<String, dynamic> r) {
    _loaded = true;
    _available = r['available'] == true;
    _page = r['page'] as String? ?? '';
    _key = r['key'] as String? ?? '';
    _phones = [for (final d in (r['devices'] as List?) ?? const []) _Phone.fromJson(d as Map<String, dynamic>)];
  }

  Future<void> _load() async {
    _link.device().then((id) => mounted ? setState(() => _mine = id) : null).ignore();
    await run(() async => _read(await widget.api.get('/notifications/phone')));
  }

  Future<void> _open() => run(() async {
        final url = Uri.parse(_page).replace(queryParameters: {'k': _key, 'l': AppSettings.instance.lang.name});
        if (!await Device.openLink('$url')) throw ApiException(tr('Impossible d’ouvrir le navigateur.'));
      });

  Future<void> _test() => run(() async {
        _sent = null;
        _sent = (await widget.api.post('/notifications/phone/test', null))['sent'] == true;
        if (_sent == false) _read(await widget.api.get('/notifications/phone')); // un téléphone a pu se délier
      });

  Future<void> _remove(_Phone p) async {
    final ok = await confirmDialog(context,
        title: tr('Retirer ce téléphone ?'), text: tr('Il ne sonnera plus quand DerrickSafe est fermé.'), action: tr('Retirer'), danger: true);
    if (!ok || !mounted) return;
    await run(() async {
      _read(await _link.unlink(p.id));
      if (p.id == _mine) _mine = null;
      _sent = null;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: TopBar(title: tr('Alertes sur le téléphone')),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
          if (!_loaded && busy) const Center(child: Padding(padding: EdgeInsets.all(24), child: Spinner(size: 32))),
          if (_loaded && !_available) AppCard(child: Text(tr('Les alertes ne sont pas activées sur ce serveur.'))),
          if (_loaded && _available) ...[
            if (_here) _ready() else ..._steps(),
            if (_phones.isNotEmpty) ...[
              const SizedBox(height: 22),
              AppGroup(inset: 16, children: [for (final p in _phones) _row(p)]),
              const SizedBox(height: 18),
              OutlinedButton.icon(key: const Key('test-alert'), onPressed: busy ? null : _test, icon: const AppIcon(Icons.notifications_rounded, size: 18), label: Text(tr('Envoyer une alerte d’essai'))),
              if (_sent != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    _sent! ? tr('Alerte envoyée. Verrouillez le téléphone pour l’essayer en vrai.') : tr('L’alerte n’est pas partie. Le serveur a-t-il Internet ?'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: SafeLensColors.readable(_sent! ? SafeLensColors.teal : SafeLensColors.red, on: SafeLensColors.background), fontWeight: FontWeight.w600),
                  ),
                ),
            ],
            const SizedBox(height: 22),
            Text(
              [
                tr('Ces alertes ne contiennent ni nom, ni lieu, ni détail : ouvrez DerrickSafe pour lire la suite.'),
                tr('Le téléphone respecte le mode silencieux et « Ne pas déranger ». Ces alertes ne remplacent ni la sirène ni la radio du site.'),
              ].join('\n\n'),
              style: TextStyle(color: SafeLensColors.muted, fontSize: 13.5, height: 1.4),
            ),
          ],
          FormError(error),
          if (error != null && !_loaded) TextButton(onPressed: _load, child: Text(tr('Réessayer'))),
        ]),
      );

  Widget _ready() => AppCard(
        child: Row(children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: SafeLensColors.softTeal, shape: BoxShape.circle),
            child: Center(child: AppIcon(Icons.check_rounded, size: 24, color: SafeLensColors.readable(SafeLensColors.teal, on: SafeLensColors.softTeal))),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Ce téléphone est relié'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(tr(isIos ? 'Il sonne même quand DerrickSafe est fermé. Gardez l’icône Alertes : la supprimer arrête tout.' : 'Il sonne même quand DerrickSafe est fermé.'), style: TextStyle(color: SafeLensColors.muted, height: 1.35)),
            ]),
          ),
        ]),
      );

  List<Widget> _steps() => [
        Text(
          tr(isIos
              ? 'Pour que l’iPhone sonne quand DerrickSafe est fermé, ajoutez l’icône Alertes à l’écran d’accueil. Une seule fois, sans autre application.'
              : 'Pour que le téléphone sonne quand DerrickSafe est fermé, autorisez les alertes. Une seule fois, sans autre application.'),
          style: TextStyle(color: SafeLensColors.muted, height: 1.4),
        ),
        const SizedBox(height: 20),
        _step(1, tr('Ouvrez la page Alertes'), action: tr('Ouvrir la page'), onAction: busy ? null : _open),
        if (isIos) _step(2, tr('Ajoutez-la à l’écran d’accueil'), text: tr('Dans Safari : ••• → Partager → Sur l’écran d’accueil → Ajouter.')),
        _step(isIos ? 3 : 2, tr(isIos ? 'Ouvrez la nouvelle icône Alertes' : 'Suivez la page'),
            text: tr('Touchez « Autoriser les alertes », puis « Relier à mon compte ». Vous revenez ici.')),
      ];

  Widget _row(_Phone p) => AppRow(
        key: Key('phone-${p.id}'),
        title: p.name.isEmpty ? tr('Téléphone') : p.name,
        subtitle: p.gone ? tr('Ne reçoit plus les alertes : à relier à nouveau') : tr(p.id == _mine ? 'Ce téléphone, relié le {0}' : 'Relié le {0}', [formatDay(p.linkedAt)]),
        trailing: IconButton(tooltip: tr('Retirer'), onPressed: busy ? null : () => _remove(p), icon: AppIcon(Icons.close_rounded, size: 20, color: SafeLensColors.muted)),
      );

  Widget _step(int n, String title, {String? text, String? action, VoidCallback? onAction}) => Padding(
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
              if (action != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: FilledButton.icon(
                      key: const Key('open-page'),
                      style: FilledButton.styleFrom(backgroundColor: SafeLensColors.action),
                      onPressed: onAction,
                      icon: const AppIcon(Icons.open_in_new_rounded, size: 18, color: Colors.white),
                      label: Text(action)),
                ),
            ]),
          ),
        ]),
      );
}
