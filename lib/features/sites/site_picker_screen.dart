import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import '../../core/adaptive.dart';
import '../../core/icons.dart';
import '../../core/i18n.dart';

import '../../core/theme.dart';
import '../../core/ui.dart';
import 'site.dart';

/// Choix du site sur une carte de la Tunisie. Renvoie le [Site] choisi.
class SitePickerScreen extends StatefulWidget {
  const SitePickerScreen({super.key, required this.repository, this.lat, this.lng, this.selectedId, this.mine = const {}, this.showMap = true});

  final SitesRepository repository;

  /// Position de l'inspecteur (facultative) : point bleu et tri par distance.
  final double? lat;
  final double? lng;
  final String? selectedId;

  /// Sites de l'inspecteur, affichés en premier.
  final Set<String> mine;

  /// false dans les tests (pas de tuiles réseau).
  final bool showMap;

  @override
  State<SitePickerScreen> createState() => _SitePickerScreenState();
}

class _SitePickerScreenState extends State<SitePickerScreen> with TickerProviderStateMixin {
  static const _tunisia = LatLng(33.9, 9.6);
  final _map = MapController();
  final _search = TextEditingController();
  List<Site>? _sites;
  String? _error;
  Site? _selected;
  String _query = '';

  bool get _hasMe => widget.lat != null && widget.lng != null;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() => _query = _search.text.trim().toLowerCase()));
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final all = await widget.repository.list(lat: widget.lat, lng: widget.lng);
      final s = [...all.where((x) => widget.mine.contains(x.id)), ...all.where((x) => !widget.mine.contains(x.id))];
      if (!mounted) return;
      setState(() {
        _sites = s;
        _error = null;
        _selected = s.where((x) => x.id == widget.selectedId).firstOrNull;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  List<Site> get _visible {
    final all = _sites ?? const <Site>[];
    if (_query.isEmpty) return all;
    return all
        .where((s) => [s.name, s.code ?? '', s.location ?? '', s.operator ?? '', s.kind.label]
            .any((t) => t.toLowerCase().contains(_query)))
        .toList();
  }

  /// Déplacement fluide de la carte vers [to].
  void _flyTo(LatLng to, double zoom) {
    if (!widget.showMap) return;
    final cam = _map.camera;
    final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
    final curve = CurvedAnimation(parent: c, curve: Curves.easeInOutCubic);
    final lat = Tween(begin: cam.center.latitude, end: to.latitude);
    final lng = Tween(begin: cam.center.longitude, end: to.longitude);
    final z = Tween(begin: cam.zoom, end: zoom);
    c.addListener(() => _map.move(LatLng(lat.evaluate(curve), lng.evaluate(curve)), z.evaluate(curve)));
    c.addStatusListener((s) {
      if (s == AnimationStatus.completed || s == AnimationStatus.dismissed) c.dispose();
    });
    c.forward();
  }

  void _select(Site s) {
    setState(() => _selected = s);
    FocusScope.of(context).unfocus();
    if (s.hasPosition) _flyTo(LatLng(s.lat!, s.lng!), 9);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(children: [
        Positioned.fill(child: widget.showMap ? _buildMap() : const ColoredBox(color: Color(0xFFDDEBF7))),
        // barre du haut : retour + recherche
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(children: [
              _Glass(
                child: IconButton(
                  tooltip: tr('Retour'),
                  icon: const AppIcon(Icons.arrow_back_rounded),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Glass(
                  child: TextField(
                    key: const Key('site-search'),
                    controller: _search,
                    decoration: InputDecoration(
                      hintText: tr('Chercher un site, un code, une région…'),
                      prefixIcon: const AppIcon(Icons.search_rounded),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(icon: const AppIcon(Icons.close_rounded), onPressed: _search.clear, tooltip: tr('Effacer')),
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ),
              ),
            ]),
          ).animate().fadeIn().slideY(begin: -0.4, curve: Curves.easeOutCubic),
        ),
        // bouton « ma position »
        if (_hasMe)
          Positioned(
            right: 16,
            bottom: 330,
            child: _Glass(
              child: IconButton(
                tooltip: tr('Ma position'),
                icon: const AppIcon(Icons.my_location_rounded, color: SafeLensColors.sky),
                onPressed: () => _flyTo(LatLng(widget.lat!, widget.lng!), 9),
              ),
            ),
          ),
        // panneau du bas
        Align(
          alignment: Alignment.bottomCenter,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            transitionBuilder: (c, a) => SlideTransition(
              position: Tween(begin: const Offset(0, 0.15), end: Offset.zero).animate(a),
              child: FadeTransition(opacity: a, child: c),
            ),
            child: _selected != null ? _detail(_selected!) : _list(),
          ),
        ),
      ]),
    );
  }

  Widget _buildMap() {
    final sites = _visible.where((s) => s.hasPosition).toList();
    return FlutterMap(
      mapController: _map,
      options: MapOptions(
        initialCenter: _tunisia,
        initialZoom: 5.8,
        minZoom: 5,
        maxZoom: 17,
        cameraConstraint: CameraConstraint.containCenter(
          bounds: LatLngBounds(const LatLng(29.5, 6.8), const LatLng(38.0, 12.8)),
        ),
        onTap: (_, __) => setState(() => _selected = null),
      ),
      children: [
        // Tuiles OpenStreetMap : gratuites, sans clé (attribution obligatoire).
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          maxNativeZoom: 19,
          userAgentPackageName: 'tn.etap.safelens_mobile',
        ),
        MarkerLayer(markers: [
          if (_hasMe)
            Marker(point: LatLng(widget.lat!, widget.lng!), width: 26, height: 26, child: const _MeDot()),
          for (final s in sites)
            Marker(
              point: LatLng(s.lat!, s.lng!),
              width: 58,
              height: 66,
              alignment: Alignment.topCenter,
              child: GestureDetector(
                onTap: () => _select(s),
                child: _Pin(site: s, selected: s.id == _selected?.id),
              ),
            ),
        ]),
        RichAttributionWidget(
          alignment: AttributionAlignment.bottomLeft,
          attributions: [TextSourceAttribution(tr('OpenStreetMap contributors'))],
        ),
      ],
    );
  }

  Widget _panel({required Widget child, Key? key}) => Container(
        key: key,
        decoration: BoxDecoration(
          color: SafeLensColors.background,
          borderRadius: BorderRadius.vertical(top: Radius.circular(isIos ? 20 : 30)),
          boxShadow: [BoxShadow(color: SafeLensColors.night.withValues(alpha: 0.14), blurRadius: 30, offset: const Offset(0, -6))],
        ),
        child: SafeArea(top: false, child: child),
      );

  Widget _handle() => Center(
        child: Container(
          margin: const EdgeInsets.only(top: 10, bottom: 8),
          width: 40,
          height: 5,
          decoration: BoxDecoration(color: SafeLensColors.line, borderRadius: BorderRadius.circular(3)),
        ),
      );

  Widget _list() {
    final sites = _visible;
    return _panel(
      key: const ValueKey('list'),
      child: SizedBox(
        height: 320,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _handle(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Row(children: [
              Expanded(child: Text(tr('Sites pétroliers'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
              Text(widget.mine.isNotEmpty ? tr('vos sites d’abord') : _hasMe ? tr('du plus proche') : tr('{0} sites', [sites.length]),
                  style: TextStyle(color: SafeLensColors.muted, fontWeight: FontWeight.w600, fontSize: 12.5)),
            ]),
          ),
          Expanded(
            child: _error != null
                ? Center(child: TextButton.icon(onPressed: _load, icon: const AppIcon(Icons.refresh_rounded), label: Text(tr('Réessayer'))))
                : _sites == null
                    ? const Center(child: CircularProgressIndicator(color: SafeLensColors.orange))
                    : sites.isEmpty
                        ? Center(child: Text(tr('Aucun site trouvé'), style: TextStyle(color: SafeLensColors.muted)))
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                            itemCount: sites.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (_, n) => _SiteTile(
                              site: sites[n],
                              selected: sites[n].id == widget.selectedId,
                              mine: widget.mine.contains(sites[n].id),
                              onTap: () => _select(sites[n]),
                            ).animate(delay: (40 * n.clamp(0, 8)).ms).fadeIn().slideX(begin: 0.1),
                          ),
          ),
        ]),
      ),
    );
  }

  Widget _detail(Site s) => _panel(
        key: ValueKey(s.id),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _handle(),
            Row(children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [s.kind.color, Color.lerp(s.kind.color, SafeLensColors.pink, 0.5)!]),
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: SafeLensShadows.glow(s.kind.color),
                ),
                child: AppIcon(s.kind.icon, color: Colors.white, size: 26),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  Text([s.kind.label, if (s.code != null) s.code!, if (s.operator != null) s.operator!].join(' · '),
                      style: TextStyle(color: SafeLensColors.muted, fontSize: 13)),
                ]),
              ),
              IconButton(tooltip: tr('Fermer'), onPressed: () => setState(() => _selected = null), icon: const AppIcon(Icons.close_rounded)),
            ]),
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (s.location != null) _Info(icon: Icons.place_outlined, text: s.location!),
              if (s.distanceLabel != null) _Info(icon: Icons.near_me_outlined, text: s.distanceLabel!),
              if (s.approximate) _Info(icon: Icons.info_outline_rounded, text: tr('Position approximative')),
            ]),
            const SizedBox(height: 16),
            GradientButton(
              key: const Key('site-choose'),
              label: tr('Choisir ce site'),
              icon: Icons.check_rounded,
              onPressed: () => Navigator.pop(context, s),
            ),
          ]),
        ),
      );
}

class _Glass extends StatelessWidget {
  const _Glass({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(color: SafeLensColors.card, borderRadius: BorderRadius.circular(isIos ? 14 : 18), boxShadow: isIos ? const [BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 3))] : SafeLensShadows.card),
        child: child,
      );
}

class _Pin extends StatelessWidget {
  const _Pin({required this.site, required this.selected});

  final Site site;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = site.kind.color;
    return AnimatedScale(
      scale: selected ? 1.25 : 1,
      alignment: Alignment.bottomCenter,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutBack,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [c, Color.lerp(c, SafeLensColors.pink, 0.45)!]),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: SafeLensShadows.glow(c),
          ),
          child: AppIcon(site.kind.icon, color: Colors.white, size: 20),
        ),
        CustomPaint(size: const Size(12, 8), painter: _Tip(c)),
      ]),
    );
  }
}

class _Tip extends CustomPainter {
  _Tip(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size s) {
    final p = Path()
      ..moveTo(0, 0)
      ..lineTo(s.width, 0)
      ..lineTo(s.width / 2, s.height)
      ..close();
    canvas.drawPath(p, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_Tip old) => old.color != color;
}

class _MeDot extends StatelessWidget {
  const _MeDot();

  @override
  Widget build(BuildContext context) => Stack(alignment: Alignment.center, children: [
        Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(shape: BoxShape.circle, color: SafeLensColors.sky.withValues(alpha: 0.25)),
        ).animate(onPlay: (c) => c.repeat()).scaleXY(begin: 0.6, end: 1.4, duration: 1400.ms).fadeOut(duration: 1400.ms),
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: SafeLensColors.sky,
            border: Border.all(color: Colors.white, width: 2.5),
          ),
        ),
      ]);
}

class _SiteTile extends StatelessWidget {
  const _SiteTile({required this.site, required this.selected, required this.mine, required this.onTap});

  final Site site;
  final bool selected;
  final bool mine;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        scale: 0.98,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected ? SafeLensColors.softOrange : SafeLensColors.background,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: selected ? SafeLensColors.orange : Colors.transparent, width: 1.5),
          ),
          child: Row(children: [
            SoftIcon(site.kind.icon, color: site.kind.color, background: site.kind.color.withValues(alpha: 0.14), size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(site.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text([site.kind.label, if (site.location != null) site.location!].join(' · '),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: SafeLensColors.muted, fontSize: 12.5)),
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (site.distanceLabel != null)
                Text(site.distanceLabel!, style: TextStyle(color: SafeLensColors.violet, fontWeight: FontWeight.w700, fontSize: 12.5)),
              if (mine)
                Text(tr('Mon site'), style: TextStyle(color: SafeLensColors.readable(SafeLensColors.teal), fontWeight: FontWeight.w700, fontSize: 11.5)),
            ]),
          ]),
        ),
      );
}

class _Info extends StatelessWidget {
  const _Info({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
        decoration: BoxDecoration(color: SafeLensColors.background, borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          AppIcon(icon, size: 15, color: SafeLensColors.muted),
          const SizedBox(width: 6),
          Flexible(child: Text(text, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
        ]),
      );
}
