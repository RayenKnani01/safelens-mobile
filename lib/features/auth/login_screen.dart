import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../core/i18n.dart';

import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'auth_controller.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.auth});

  final AuthController auth;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.auth.login(_email.text.trim(), _password.text);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: 360,
            child: GradientHeader(
              photo: Photos.platform,
              dust: Dust.embers,
              alignment: const Alignment(0.2, -0.2),
              radius: 40,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 28, 24, 0),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      const _Logo().animate().scale(duration: 600.ms, curve: Curves.easeOutBack),
                      const Spacer(),
                      _LangMenu(),
                    ]),
                    const SizedBox(height: 22),
                    Text(tr('Bon retour !'),
                            style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: -0.8))
                        .animate()
                        .fadeIn(delay: 150.ms)
                        .slideY(begin: 0.3, curve: Curves.easeOut),
                    const SizedBox(height: 6),
                    Text(tr('Connectez-vous pour signaler un danger sur site.'),
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 15))
                        .animate()
                        .fadeIn(delay: 250.ms),
                  ]),
                ),
              ),
            ),
          ),
          Transform.translate(
            offset: const Offset(0, -80),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: AppCard(
                radius: 28,
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                child: Form(
                  key: _formKey,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    TextFormField(
                      key: const Key('email'),
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.username],
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: tr('E-mail professionnel'),
                        prefixIcon: const Icon(Icons.mail_outline_rounded),
                      ),
                      validator: (v) => (v == null || !v.contains('@')) ? tr('Saisissez un e-mail valide') : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      key: const Key('password'),
                      controller: _password,
                      obscureText: _obscure,
                      autofillHints: const [AutofillHints.password],
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: tr('Mot de passe'),
                        prefixIcon: const Icon(Icons.lock_outline_rounded),
                        suffixIcon: IconButton(
                          tooltip: _obscure ? tr('Afficher') : tr('Masquer'),
                          icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      validator: (v) => (v == null || v.isEmpty) ? tr('Saisissez votre mot de passe') : null,
                    ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 250),
                      child: _error == null
                          ? const SizedBox(width: double.infinity)
                          : Padding(
                              padding: const EdgeInsets.only(top: 16),
                              child: _ErrorBox(message: _error!).animate().shake(hz: 3, offset: const Offset(6, 0)),
                            ),
                    ),
                    const SizedBox(height: 24),
                    GradientButton(
                      key: const Key('submit'),
                      label: _busy ? tr('Connexion…') : tr('Se connecter'),
                      busy: _busy,
                      onPressed: _submit,
                    ),
                  ]),
                ),
              ),
            ).animate().fadeIn(delay: 200.ms, duration: 500.ms).slideY(begin: 0.15, curve: Curves.easeOutCubic),
          ),
          Transform.translate(
            offset: const Offset(0, -60),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const Icon(Icons.lock_rounded, size: 15, color: SafeLensColors.muted),
              const SizedBox(width: 6),
              Text(tr('Connexion chiffrée · SafeLens pour ETAP'), style: const TextStyle(color: SafeLensColors.muted, fontSize: 12)),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: 0.5), width: 1.5),
      ),
      child: const Icon(Icons.verified_user_rounded, color: Colors.white, size: 34),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: SafeLensColors.softRed, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        const Icon(Icons.error_outline_rounded, color: SafeLensColors.red, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(message, style: const TextStyle(color: SafeLensColors.red, fontWeight: FontWeight.w600))),
      ]),
    );
  }
}


/// Choix de la langue, avant même la connexion.
class _LangMenu extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final settings = AppSettings.instance;
    return PopupMenuButton<AppLang>(
      key: const Key('login-language'),
      tooltip: tr('Langue de l’application'),
      onSelected: settings.setLang,
      itemBuilder: (_) => [for (final l in AppLang.values) PopupMenuItem(value: l, child: Text(l.label))],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.translate_rounded, color: Colors.white, size: 18),
          const SizedBox(width: 6),
          Text(settings.lang.label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }
}
