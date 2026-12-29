import 'package:flutter/material.dart';

import '../../core/i18n.dart';
import '../../core/motion.dart';
import '../../core/success.dart';
import '../../core/ui.dart';
import 'account_api.dart';
import 'auth_widgets.dart';
import 'user.dart';

/// Première connexion d'une personne invitée : code reçu par e-mail ou donné par l'administrateur.
class InvitationScreen extends StatefulWidget {
  const InvitationScreen({super.key, required this.account});

  final AccountApi account;

  @override
  State<InvitationScreen> createState() => _InvitationScreenState();
}

class _InvitationScreenState extends State<InvitationScreen> with FormRunner {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    for (final c in [_email, _code, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _accept() async {
    if (!_formKey.currentState!.validate()) return;
    Role? role;
    final ok = await run(() async => role = await widget.account.acceptInvite(_email.text.trim(), _code.text, _password.text));
    if (!ok || !mounted) return;
    final nav = Navigator.of(context);
    await showSuccess(context,
        title: tr('Compte activé'),
        subtitle: tr(mobileRoles.contains(role) ? 'Connectez-vous avec votre nouveau mot de passe.' : 'Votre rôle utilise le site web DerrickSafe.'));
    nav.pop(_email.text.trim());
  }

  @override
  Widget build(BuildContext context) => Form(
        key: _formKey,
        child: AuthScaffold(
          photo: Photos.pumpjack,
          title: tr('Activer mon compte'),
          subtitle: tr('Recopiez le code de l’invitation et choisissez votre mot de passe.'),
          children: [
            EmailField(key: const Key('email'), controller: _email),
            const SizedBox(height: 14),
            CodeField(controller: _code, label: tr('Code d’invitation')),
            const SizedBox(height: 14),
            PasswordField(key: const Key('password'), controller: _password, isNew: true, onSubmitted: _accept),
            FormError(error),
            const SizedBox(height: 20),
            GradientButton(key: const Key('submit'), label: tr('Activer mon compte'), busy: busy, onPressed: _accept),
          ],
        ),
      );
}
