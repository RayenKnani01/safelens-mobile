import 'package:flutter/material.dart';

import '../../core/i18n.dart';
import '../../core/success.dart';
import '../../core/ui.dart';
import 'account_api.dart';
import 'auth_widgets.dart';
import 'user.dart';

/// Demande de compte : adresse vérifiée par un code, puis décision d'un administrateur.
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key, required this.account});

  final AccountApi account;

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> with FormRunner {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _note = TextEditingController();
  final _code = TextEditingController();
  Role _role = Role.inspector;
  Challenge? _challenge;
  List<String> _domains = const [];
  bool _open = true;

  @override
  void initState() {
    super.initState();
    widget.account.options().then((o) {
      if (!mounted) return;
      setState(() {
        _open = o.signup;
        _domains = o.domains;
      });
    }).catchError((_) {});
  }

  @override
  void dispose() {
    for (final c in [_name, _email, _password, _note, _code]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _start() async {
    if (!_formKey.currentState!.validate()) return;
    await run(() async {
      _challenge = await widget.account
          .register(fullName: _name.text.trim(), email: _email.text.trim(), password: _password.text, role: _role, note: _note.text.trim());
      _code.clear();
    });
  }

  Future<void> _confirm(String code) async {
    final ok = await run(() => widget.account.verifyRegister(_challenge!.id, code));
    if (!mounted) return;
    if (!ok) return _code.clear();
    final nav = Navigator.of(context);
    await showSuccess(context,
        title: tr('Demande envoyée'), subtitle: tr('Un administrateur va la vérifier et choisir vos sites. Vous recevrez un e-mail avec sa réponse.'));
    nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = _challenge;
    if (c != null) {
      return AuthScaffold(
        key: const ValueKey('code-step'),
        title: tr('Vérifiez votre adresse'),
        subtitle: tr('Un code a été envoyé à {0}. Il expire dans 10 minutes.', [c.emailHint]),
        children: [
          CodeField(controller: _code, onComplete: _confirm),
          FormError(error),
          const SizedBox(height: 16),
          GradientButton(label: tr(busy ? 'Vérification…' : 'Valider'), busy: busy, onPressed: () => _confirm(_code.text)),
          const SizedBox(height: 14),
          ResendCode(onResend: () => widget.account.resend(c.id)),
          TextButton(onPressed: () => setState(() => _challenge = error = null), child: Text(tr('Corriger mes informations'))),
        ],
      );
    }
    if (!_open) {
      return AuthScaffold(title: tr('Demander un compte'), children: [
        Text(tr('Les demandes de compte sont fermées. Demandez une invitation à un administrateur.'), style: const TextStyle(height: 1.45)),
      ]);
    }
    return AuthScaffold(title: tr('Demander un compte'), subtitle: tr('Un administrateur valide chaque demande.'), children: [
      Form(
        key: _formKey,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextFormField(
            key: const Key('name'),
            controller: _name,
            textCapitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.name],
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(labelText: tr('Nom complet'), prefixIcon: const Icon(Icons.person_outline_rounded)),
            validator: (v) => (v ?? '').trim().length < 2 ? tr('Saisissez votre nom complet') : null,
          ),
          const SizedBox(height: 14),
          EmailField(
              key: const Key('email'),
              controller: _email,
              helper: _domains.isEmpty ? null : tr('Adresses acceptées : {0}', [_domains.map((d) => '@$d').join(', ')])),
          const SizedBox(height: 14),
          PasswordField(key: const Key('password'), controller: _password, isNew: true),
          const SizedBox(height: 14),
          DropdownButtonFormField<Role>(
            key: const Key('role'),
            initialValue: _role,
            isExpanded: true, // libellés longs en arabe : coupés plutôt que débordants
            decoration: InputDecoration(labelText: tr('Votre fonction'), prefixIcon: const Icon(Icons.badge_outlined)),
            items: [for (final r in [Role.inspector, Role.supervisor, Role.hseManager, Role.viewer]) DropdownMenuItem(value: r, child: Text(r.label))],
            onChanged: (r) => setState(() => _role = r ?? _role),
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _note,
            maxLength: 300,
            maxLines: 2,
            decoration: InputDecoration(labelText: tr('Message pour l’administrateur (facultatif)'), counterText: ''),
          ),
        ]),
      ),
      FormError(error),
      const SizedBox(height: 20),
      GradientButton(key: const Key('submit'), label: tr(busy ? 'Envoi…' : 'Recevoir le code'), busy: busy, onPressed: _start),
    ]);
  }
}
