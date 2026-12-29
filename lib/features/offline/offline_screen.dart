import 'package:flutter/material.dart';

import '../../core/adaptive.dart';
import '../../core/api_client.dart';
import '../../core/i18n.dart';
import '../../core/icons.dart';
import '../../core/offline_cache.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'voice_packs.dart';

/// Ce que le téléphone sait faire sans réseau, et les modèles de parole à garder dessus.
class OfflineScreen extends StatefulWidget {
  const OfflineScreen({super.key, required this.api, this.packs});

  final ApiClient api;
  final VoicePacks? packs;

  @override
  State<OfflineScreen> createState() => _OfflineScreenState();
}

class _OfflineScreenState extends State<OfflineScreen> {
  late final VoicePacks _packs = widget.packs ?? VoicePacks.instance;
  String? _error;
  bool _checked = false;
  int? _sites;
  DateTime? _sitesAt;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      await _packs.refresh(widget.api);
      await OfflineCache.instance.put('sites', await widget.api.getList('/sites'));
    } catch (e) {
      if (!isNetworkError(e)) _error = errorText(e);
    }
    final sites = await OfflineCache.instance.read<List<dynamic>>('sites');
    final at = await OfflineCache.instance.savedAt('sites');
    if (!mounted) return;
    setState(() {
      _checked = true;
      _sites = sites?.length;
      _sitesAt = at;
    });
  }

  Future<void> _download(VoicePack p) async {
    setState(() => _error = null);
    try {
      await _packs.download(widget.api, p);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _remove(VoicePack p) async {
    final yes = await confirmDialog(context,
        title: tr('Supprimer « {0} » ?', [p.label]), text: tr('Sans réseau, les notes dans cette langue ne rempliront plus le rapport.'), action: tr('Supprimer'), danger: true);
    if (yes) await _packs.remove(p);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: TopBar(title: tr('Mode hors ligne')),
        body: ListenableBuilder(
          listenable: _packs,
          builder: (context, _) => ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
            Text(tr('Sans réseau, signalez comme d’habitude. Le rapport reste sur le téléphone et part tout seul quand la connexion revient.'),
                style: TextStyle(color: SafeLensColors.muted, height: 1.4)),
            const SizedBox(height: 22),
            SectionTitle(tr('Prêt sans réseau')),
            const SizedBox(height: 10),
            AppGroup(children: [
              AppRow(icon: Icons.photo_camera_rounded, color: SafeLensColors.action, title: tr('Photos'), subtitle: tr('Casque, gilet, feu, fumée et déversement repérés'), trailing: _check(true)),
              AppRow(
                icon: Icons.map_rounded,
                color: const Color(0xFF34A853),
                title: tr('Sites'),
                subtitle: _sites == null
                    ? tr('Connectez-vous une fois au serveur pour les garder')
                    : tr('{0} sites gardés, liste du {1}', [_sites, _day(_sitesAt)]),
                trailing: _check(_sites != null),
              ),
            ]),
            const SizedBox(height: 26),
            SectionTitle(tr('Note vocale')),
            const SizedBox(height: 6),
            Text(tr('Téléchargez votre langue en Wi-Fi : la note remplira le rapport même sans réseau.'), style: TextStyle(color: SafeLensColors.muted, height: 1.4)),
            const SizedBox(height: 10),
            if (!_checked && _packs.all.isEmpty) const Center(child: Padding(padding: EdgeInsets.all(20), child: Spinner(size: 30))),
            if (_checked && _packs.all.isEmpty)
              AppCard(child: Text(widget.api.online.value ? tr('Ce serveur ne propose pas encore de langue.') : tr('Serveur injoignable : connectez-vous pour voir les langues.'))),
            if (_packs.all.isNotEmpty) AppGroup(children: [for (final p in _packs.all) _pack(p)]),
            if (_error != null) ...[
              const SizedBox(height: 14),
              Text(_error!, style: TextStyle(color: SafeLensColors.readable(SafeLensColors.red, on: SafeLensColors.background), fontWeight: FontWeight.w600)),
            ],
          ]),
        ),
      );

  static String _day(DateTime? d) => d == null ? '' : '${'${d.day}'.padLeft(2, '0')}/${'${d.month}'.padLeft(2, '0')} ${'${d.hour}'.padLeft(2, '0')}:${'${d.minute}'.padLeft(2, '0')}';

  Widget _check(bool ok) => AppIcon(ok ? Icons.check_circle_rounded : Icons.error_outline_rounded,
      size: 22, color: ok ? SafeLensColors.readable(SafeLensColors.teal) : SafeLensColors.readable(SafeLensColors.amber));

  Widget _pack(VoicePack p) {
    final loading = _packs.isLoading(p.id), installed = _packs.isInstalled(p.id);
    final row = AppRow(
      key: Key('pack-${p.id}'),
      icon: Icons.mic_rounded,
      color: SafeLensColors.brandPetrol,
      title: p.label,
      subtitle: loading
          ? tr('{0} % de {1}', [(_packs.progress(p) * 100).floor(), p.sizeLabel])
          : installed
              ? tr('Sur ce téléphone · {0}', [p.sizeLabel])
              : p.sizeLabel,
      trailing: TextButton(
        key: Key('pack-action-${p.id}'),
        onPressed: loading ? _packs.cancel : _packs.busy ? null : () => installed ? _remove(p) : _download(p),
        child: Text(loading ? tr('Arrêter') : installed ? tr('Supprimer') : tr('Télécharger')),
      ),
    );
    if (!loading) return row;
    return Column(children: [
      row,
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        child: ClipRRect(borderRadius: BorderRadius.circular(9), child: LinearProgressIndicator(value: _packs.progress(p), minHeight: 5, color: SafeLensColors.teal, backgroundColor: SafeLensColors.line)),
      ),
    ]);
  }
}
