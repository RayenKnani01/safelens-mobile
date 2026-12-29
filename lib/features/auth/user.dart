import '../../core/i18n.dart';

enum Role { inspector, supervisor, hseManager, admin, viewer }

Role roleFromApi(String value) => switch (value) {
      'inspector' => Role.inspector,
      'supervisor' => Role.supervisor,
      'hse_manager' => Role.hseManager,
      'admin' => Role.admin,
      _ => Role.viewer,
    };

String roleToApi(Role r) => r == Role.hseManager ? 'hse_manager' : r.name;

extension RoleLabel on Role {
  String get label => switch (this) {
        Role.inspector => tr('Inspecteur'),
        Role.supervisor => tr('Superviseur'),
        Role.hseManager => tr('Responsable HSE'),
        Role.admin => tr('Administrateur'),
        Role.viewer => tr('Direction'),
      };
}

/// Rôles autorisés sur l'application mobile (terrain).
const mobileRoles = {Role.inspector, Role.supervisor, Role.hseManager};

class User {
  const User({required this.id, required this.fullName, required this.email, required this.role, this.siteId, this.siteIds = const {}, this.totpEnabled = false, this.photo});

  factory User.fromJson(Map<String, dynamic> json) => User(
        id: json['id'] as String,
        fullName: json['fullName'] as String,
        email: json['email'] as String,
        role: roleFromApi(json['role'] as String),
        siteId: json['siteId'] as String?,
        siteIds: {...((json['siteIds'] as List?) ?? [if (json['siteId'] != null) json['siteId']]).cast<String>()},
        totpEnabled: json['totpEnabled'] == true,
        photo: json['photo'] as String?,
      );

  final String id;
  final String fullName;
  final String email;
  final Role role;
  final String? siteId;

  /// Sites où il travaille : proposés en premier, sans empêcher de signaler ailleurs.
  final Set<String> siteIds;

  /// Application d'authentification activée.
  final bool totpEnabled;

  /// Adresse de la photo de profil sur le serveur ; elle change avec la photo.
  final String? photo;

  /// Responsable HSE : partout ; superviseur : sur ses sites, ou partout s'il n'en a pas.
  bool decidesOn(String siteId) => role == Role.hseManager || (role == Role.supervisor && (siteIds.isEmpty || siteIds.contains(siteId)));

  User withTotp(bool on) =>
      User(id: id, fullName: fullName, email: email, role: role, siteId: siteId, siteIds: siteIds, totpEnabled: on, photo: photo);

  String get firstName => fullName.split(' ').first;
}
