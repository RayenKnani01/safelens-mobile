import 'package:flutter/material.dart';
import '../../core/adaptive.dart';
import '../../core/icons.dart';

import '../../core/api_client.dart';
import '../../core/i18n.dart';
import '../../core/server_address.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'auth_widgets.dart';

/// Adresse de l'ordinateur où SafeLens tourne : trouvée sur le Wi-Fi, ou saisie. Enregistrée seulement si elle répond.
class ServerScreen extends StatefulWidget {
  const ServerScreen({super.key, required this.api, required this.server});

  final ApiClient api;
  final ServerAddress server;

  @override
  State<ServerScreen> createState() => _ServerScreenState();
}

class _ServerScreenState extends State<ServerScreen> with FormRunner {
  late final _address = TextEditingController(
      text: ServerAddress.unusable(widget.api.dio.options.baseUrl) ? '' : widget.api.dio.options.baseUrl.replaceFirst('http://', ''));
  bool _searching = false;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    setState(() => _searching = true);
    await run(() async {
      final url = await widget.server.search();
      if (url == null) {
        throw ApiException(tr('Aucun serveur trouvé. L’ordinateur et le téléphone doivent être sur le même Wi-Fi, et SafeLens démarré. Sur iPhone, acceptez l’accès au réseau local, puis réessayez.'));
      }
      _address.text = url.replaceFirst('http://', '');
    });
    if (!mounted) return;
    setState(() => _searching = false);
    if (error == null) await _save();
  }

  Future<void> _save() async {
    final ok = await run(() async {
      final url = ServerAddress.normalize(_address.text);
      if (url == null) throw ApiException(tr('Adresse incorrecte. Exemple : 192.168.1.20'));
      if (!await widget.server.probe(url)) throw ApiException(tr('SafeLens ne répond pas à cette adresse.'));
      await widget.server.save(widget.api, url);
    });
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => AuthScaffold(title: tr('Serveur'), subtitle: tr('L’ordinateur où SafeLens est installé.'), children: [
        GradientButton(
          key: const Key('search-server'),
          label: _searching ? tr('Recherche…') : tr('Chercher sur ce Wi-Fi'),
          icon: Icons.wifi_find_rounded,
          busy: busy && _searching,
          onPressed: busy ? null : _search,
        ),
        const SizedBox(height: 22),
        Text(tr('Ou saisissez l’adresse affichée au démarrage du serveur :'), style: TextStyle(color: SafeLensColors.muted, height: 1.4)),
        const SizedBox(height: 12),
        TextField(
          key: const Key('address'),
          controller: _address,
          keyboardType: TextInputType.url,
          textDirection: TextDirection.ltr,
          autocorrect: false,
          enableSuggestions: false,
          onSubmitted: (_) => _save(),
          decoration: InputDecoration(labelText: tr('Adresse du serveur'), hintText: '192.168.1.20', prefixIcon: const AppIcon(Icons.dns_outlined)),
        ),
        FormError(error),
        const SizedBox(height: 16),
        FilledButton(key: const Key('save-server'), onPressed: busy ? null : _save, child: Text(busy && !_searching ? tr('Vérification…') : tr('Enregistrer'))),
      ]);
}
