enum Role { inspector, supervisor, hseManager, admin, viewer }

Role roleFromApi(String value) => switch (value) {
      'inspector' => Role.inspector,
      'supervisor' => Role.supervisor,
      'hse_manager' => Role.hseManager,
      'admin' => Role.admin,
      _ => Role.viewer,
    };

extension RoleLabel on Role {
  String get label => switch (this) {
        Role.inspector => 'Inspecteur',
        Role.supervisor => 'Superviseur',
        Role.hseManager => 'Responsable HSE',
        Role.admin => 'Administrateur',
        Role.viewer => 'Direction',
      };
}

/// Rôles autorisés sur l'application mobile (terrain).
const mobileRoles = {Role.inspector, Role.supervisor, Role.hseManager};

class User {
  const User({required this.id, required this.fullName, required this.email, required this.role, this.siteId});

  factory User.fromJson(Map<String, dynamic> json) => User(
        id: json['id'] as int,
        fullName: json['full_name'] as String,
        email: json['email'] as String,
        role: roleFromApi(json['role'] as String),
        siteId: json['site_id'] as int?,
      );

  final int id;
  final String fullName;
  final String email;
  final Role role;
  final int? siteId;

  String get firstName => fullName.split(' ').first;
}
