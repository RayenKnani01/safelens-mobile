import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/core/api_client.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/core/token_storage.dart';
import 'package:safelens_mobile/features/auth/auth_controller.dart';
import 'package:safelens_mobile/features/auth/login_screen.dart';
import 'package:safelens_mobile/features/auth/user.dart';

void main() {
  testWidgets('login form validates empty fields', (tester) async {
    final auth = AuthController(ApiClient(tokens: TokenStorage()));
    await tester.pumpWidget(MaterialApp(theme: SafeLensTheme.light, home: LoginScreen(auth: auth)));

    await tester.tap(find.byKey(const Key('submit')));
    await tester.pump();

    expect(find.text('Saisissez un e-mail valide'), findsOneWidget);
    expect(find.text('Saisissez votre mot de passe'), findsOneWidget);
  });

  test('roles map from API values', () {
    expect(roleFromApi('hse_manager'), Role.hseManager);
    expect(roleFromApi('inspector').label, 'Inspecteur');
    expect(mobileRoles.contains(Role.viewer), isFalse);
  });

  test('user parses /auth/me payload', () {
    final u = User.fromJson({
      'id': 3,
      'full_name': 'Sami Ben Ali',
      'email': 'sami@test.tn',
      'role': 'supervisor',
      'site_id': null,
    });
    expect(u.firstName, 'Sami');
    expect(u.role, Role.supervisor);
  });
}
