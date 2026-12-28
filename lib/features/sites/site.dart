import 'dart:math';

import 'package:flutter/material.dart';
import '../../core/i18n.dart';

import '../../core/api_client.dart';
import '../../core/offline_cache.dart';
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
    this.assemblyPoint = '',
    this.emergencyPhone = '',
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
        assemblyPoint: j['assemblyPoint'] as String? ?? '',
        emergencyPhone: j['emergencyPhone'] as String? ?? '',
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

  /// Où se retrouver, et qui appeler sur place : gardés sur le téléphone pour servir sans réseau.
  final String assemblyPoint;
  final String emergencyPhone;

  bool get hasPosition => lat != null && lng != null;

  String? get distanceLabel {
    final d = distanceKm;
    if (d == null) return null;
    return d < 1 ? tr('sur place') : d < 10 ? tr('{0} km', [d.toStringAsFixed(1)]) : tr('{0} km', [d.round()]);
  }
}

/// Sites du plus proche au plus loin de la position donnée, comme le fait le serveur ; par nom sans position.
List<Site> sortByDistance(List<Site> sites, double? lat, double? lng) {
  double? km(Site s) {
    if (lat == null || lng == null || !s.hasPosition) return null;
    double r(double d) => d * pi / 180;
    final h = pow(sin(r(s.lat! - lat) / 2), 2) + cos(r(lat)) * cos(r(s.lat!)) * pow(sin(r(s.lng! - lng) / 2), 2);
    return (2 * 6371 * asin(sqrt(h)) * 10).round() / 10;
  }

  final out = [
    for (final s in sites)
      Site(id: s.id, name: s.name, kind: s.kind, code: s.code, location: s.location, operator: s.operator, lat: s.lat, lng: s.lng, approximate: s.approximate, distanceKm: km(s), assemblyPoint: s.assemblyPoint, emergencyPhone: s.emergencyPhone),
  ];
  return out..sort((a, b) => lat == null || lng == null
      ? a.name.toLowerCase().compareTo(b.name.toLowerCase())
      : (a.distanceKm ?? double.infinity).compareTo(b.distanceKm ?? double.infinity));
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
    var fresh = false;
    final res = await OfflineCache.instance.through('sites', () async {
      final r = await api.getList('/sites$q');
      fresh = true;
      return r;
    });
    final sites = res.map((j) => Site.fromJson(j as Map<String, dynamic>)).toList();
    // Sans réseau, les distances de la copie datent d'un autre endroit : on les recalcule ici.
    return fresh ? sites : sortByDistance(sites, lat, lng);
  }
}
