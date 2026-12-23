import 'package:flutter/material.dart';

import '../../core/i18n.dart';
import '../../core/motion.dart';
import '../../core/success.dart';
import '../../core/ui.dart';
import 'account_api.dart';
import 'auth_widgets.dart';

/// Mot de passe oublié : adresse, code reçu par e-mail, nouveau mot de passe.
class ForgotScreen extends StatefulWidget {
  const ForgotScreen({super.key, required this.account, this.email = ''});

  final AccountApi account;
  final String email;

  @override
  State<ForgotScreen> createState() => _ForgotScreenState();
}

class _ForgotScreenState extends State<ForgotScreen> with FormRunner {
  final _formKey = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController();
  final _password = TextEditingController();
  Challenge? _challenge;

  @override
  void dispose() {
    for (final c in [_email, _code, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _start() async {
    if (!_formKey.currentState!.validate()) return;
    await run(() async => _challenge = await widget.account.forgot(_email.text.trim()));
  }

  Future<void> _reset() async {
    if (!_formKey.currentState!.validate()) return;
    final ok = await run(() => widget.account.reset(_challenge!.id, _code.text, _password.text));
    if (!ok || !mounted) return;
    final nav = Navigator.of(context);
    await showSuccess(context, title: tr('Mot de passe changé'), subtitle: tr('Connectez-vous avec le nouveau mot de passe.'));
    nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = _challenge;
    return Form(
      key: _formKey,
      child: c == null
          ? AuthScaffold(
              key: const ValueKey('email-step'),
              photo: Photos.dunes,
              title: tr('Mot de passe oublié'),
              subtitle: tr('Saisissez votre adresse : vous recevrez un code.'),
              children: [
                EmailField(key: const Key('email'), controller: _email),
                FormError(error),
                const SizedBox(height: 20),
                GradientButton(key: const Key('submit'), label: tr(busy ? 'Envoi…' : 'Recevoir le code'), busy: busy, onPressed: _start),
              ],
            )
          : AuthScaffold(
              key: const ValueKey('code-step'),
              photo: Photos.dunes,
              title: tr('Nouveau mot de passe'),
              subtitle: tr('Si {0} a un compte actif, un code vient d’y être envoyé.', [c.emailHint]),
              children: [
                CodeField(controller: _code),
                const SizedBox(height: 14),
                PasswordField(key: const Key('password'), controller: _password, isNew: true, label: tr('Nouveau mot de passe'), onSubmitted: _reset),
                FormError(error),
                const SizedBox(height: 20),
                GradientButton(key: const Key('submit'), label: tr('Changer le mot de passe'), busy: busy, onPressed: _reset),
                const SizedBox(height: 14),
                ResendCode(onResend: () => widget.account.resend(c.id)),
                TextButton(onPressed: () => setState(() => (_challenge, error) = (null, null)), child: Text(tr('Changer d’adresse'))),
              ],
            ),
    );
  }
}
