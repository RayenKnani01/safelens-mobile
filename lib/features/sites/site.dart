import 'package:flutter/material.dart';
import '../../core/i18n.dart';

import '../../core/api_client.dart';
import '../../core/theme.dart';

enum SiteKind { field, offshore, terminal, plant, refinery, office }

extension SiteKindX on SiteKind {
  static SiteKind parse(String? v) => SiteKind.values.firstWhere((k) => k.name == v, orElse: () => SiteKind.field);

  String get label => switch (this) {
        SiteKind.field => tr('Champ'),
        SiteKind.offshore => tr('Offshore'),
        SiteKind.terminal => tr('Terminal'),
        SiteKind.plant => tr('Usine gaz'),
        SiteKind.refinery => tr('Raffinerie'),
        SiteKind.office => tr('Bureau'),
      };

  IconData get icon => switch (this) {
        SiteKind.field => Icons.oil_barrel_rounded,
        SiteKind.offshore => Icons.water_rounded,
        SiteKind.terminal => Icons.directions_boat_rounded,
        SiteKind.plant => Icons.local_fire_department_rounded,
        SiteKind.refinery => Icons.factory_rounded,
        SiteKind.office => Icons.apartment_rounded,
      };

  Color get color => switch (this) {
        SiteKind.field => SafeLensColors.orange,
        SiteKind.offshore => SafeLensColors.sky,
        SiteKind.terminal => SafeLensColors.violet,
        SiteKind.plant => SafeLensColors.pink,
        SiteKind.refinery => SafeLensColors.amber,
        SiteKind.office => SafeLensColors.teal,
      };
}

/// Site pétrolier ou gazier (champ, plateforme, terminal…).
class Site {
  const Site({
    required this.id,
    required this.name,
    required this.kind,
    this.code,
    this.location,
    this.operator,
    this.lat,
    this.lng,
    this.approximate = true,
    this.distanceKm,
  });

  factory Site.fromJson(Map<String, dynamic> j) => Site(
        id: j['id'] as String,
        name: j['name'] as String,
        kind: SiteKindX.parse(j['kind'] as String?),
        code: j['code'] as String?,
        location: j['location'] as String?,
        operator: j['operator'] as String?,
        lat: (j['lat'] as num?)?.toDouble(),
        lng: (j['lng'] as num?)?.toDouble(),
        approximate: (j['approximate'] as bool?) ?? true,
        distanceKm: (j['distanceKm'] as num?)?.toDouble(),
      );

  final String id;
  final String name;
  final SiteKind kind;
  final String? code;
  final String? location;
  final String? operator;
  final double? lat;
  final double? lng;
  final bool approximate;

  /// Distance à la position de l'inspecteur (km), si connue.
  final double? distanceKm;

  bool get hasPosition => lat != null && lng != null;

  String? get distanceLabel {
    final d = distanceKm;
    if (d == null) return null;
    return d < 1 ? tr('sur place') : d < 10 ? tr('{0} km', [d.toStringAsFixed(1)]) : tr('{0} km', [d.round()]);
  }
}

/// Site à proposer à l'inspecteur : à moins de 30 km, un de ses sites d'abord ; sinon son seul site, s'il n'en a qu'un.
/// [sites] est trié du plus proche au plus loin.
Site? siteToSuggest(List<Site> sites, Set<String> mine) {
  final near = sites.where((s) => (s.distanceKm ?? double.infinity) <= 30);
  return near.where((s) => mine.contains(s.id)).firstOrNull ??
      near.firstOrNull ??
      (mine.length == 1 ? sites.where((s) => mine.contains(s.id)).firstOrNull : null);
}

class SitesRepository {
  SitesRepository(this.api);

  final ApiClient api;

  /// Sites actifs ; du plus proche au plus loin si la position est connue.
  Future<List<Site>> list({double? lat, double? lng}) async {
    final q = lat != null && lng != null ? '?lat=$lat&lng=$lng' : '';
    final res = await api.getList('/sites$q');
    return res.map((j) => Site.fromJson(j as Map<String, dynamic>)).toList();
  }
}
