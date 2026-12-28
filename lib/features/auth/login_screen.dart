import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../core/adaptive.dart';
import '../../core/icons.dart';
import '../../core/api_client.dart';
import '../../core/i18n.dart';

import '../../core/motion.dart';
import '../../core/server_address.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'account_api.dart';
import 'auth_controller.dart';
import 'auth_widgets.dart';
import 'forgot_screen.dart';
import 'invitation_screen.dart';
import 'register_screen.dart';
import 'server_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.auth, this.server});

  final AuthController auth;
  final ServerAddress? server;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with FormRunner {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  Challenge? _challenge;
  bool _recovery = false;
  bool _signup = true;

  @override
  void initState() {
    super.initState();
    if (ServerAddress.unusable(_serverUrl)) {
      // Premier lancement sur un iPhone : rien ne marche sans l'adresse du serveur.
      WidgetsBinding.instance.addPostFrameCallback((_) => _chooseServer());
    } else {
      _loadOptions();
    }
  }

  String get _serverUrl => widget.auth.api.dio.options.baseUrl;

  void _loadOptions() => widget.auth.account.options().then((o) {
        if (mounted) setState(() => _signup = o.signup);
      }).catchError((_) {});

  Future<void> _chooseServer() async {
    final changed = await Navigator.push<bool>(
        context, appRoute((_) => ServerScreen(api: widget.auth.api, server: widget.server ?? ServerAddress())));
    if (changed != true || !mounted) return;
    setState(() => error = null);
    _loadOptions();
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    await run(() async {
      final c = await widget.auth.login(_email.text.trim(), _password.text);
      if (c == null || !mounted) return;
      _code.clear();
      _challenge = c;
      _recovery = false;
    });
  }

  Future<void> _verify(String code) async {
    if (code.trim().length < 6) return;
    final ok = await run(() async {
      try {
        await widget.auth.verifyLogin(_email.text.trim(), _challenge!.id, code.trim());
      } on ApiException catch (e) {
        // Compte réservé au web, bloqué ou désactivé : le code ne sert plus à rien.
        if (e.statusCode != null && e.statusCode != 400) _challenge = null;
        rethrow;
      }
    });
    if (!ok && mounted) _code.clear();
  }

  Future<void> _open(Widget screen) async {
    final email = await Navigator.push(context, appRoute<String>((_) => screen));
    if (email != null && mounted) setState(() => _email.text = email);
  }

  String get _intro {
    final c = _challenge;
    if (c == null) return tr('Connectez-vous pour signaler un danger sur site.');
    if (_recovery) return tr('Saisissez l’un de vos codes de secours. Il ne servira qu’une fois.');
    if (c.totp) return tr('Ouvrez votre application d’authentification et recopiez le code SafeLens.');
    return tr('Nouvel appareil : un code a été envoyé à {0}. Il expire dans 10 minutes.', [c.emailHint]);
  }

  Widget _loginForm() => Form(
        key: _formKey,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          EmailField(key: const Key('email'), controller: _email),
          const SizedBox(height: 16),
          PasswordField(key: const Key('password'), controller: _password, onSubmitted: _submit),
          FormError(error),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              key: const Key('forgot'),
              onPressed: () => _open(ForgotScreen(account: widget.auth.account, email: _email.text.trim())),
              child: Text(tr('Mot de passe oublié ?')),
            ),
          ),
          const SizedBox(height: 8),
          GradientButton(key: const Key('submit'), label: tr(busy ? 'Connexion…' : 'Se connecter'), busy: busy, onPressed: _submit),
          const SizedBox(height: 10),
          Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
            if (_signup)
              TextButton(key: const Key('register'), onPressed: () => _open(RegisterScreen(account: widget.auth.account)), child: Text(tr('Demander un compte'))),
            TextButton(key: const Key('invitation'), onPressed: () => _open(InvitationScreen(account: widget.auth.account)), child: Text(tr('J’ai reçu une invitation'))),
          ]),
        ]),
      );

  Widget _codeForm(Challenge c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CodeField(key: ValueKey(_recovery), controller: _code, recovery: _recovery, onComplete: _verify),
        FormError(error),
        const SizedBox(height: 16),
        GradientButton(key: const Key('verify'), label: tr(busy ? 'Vérification…' : 'Valider'), busy: busy, onPressed: () => _verify(_code.text)),
        const SizedBox(height: 14),
        if (c.totp)
          TextButton(
            key: const Key('recovery'),
            onPressed: () => setState(() {
              _recovery = !_recovery;
              error = null;
              _code.clear();
            }),
            child: Text(tr(_recovery ? 'Utiliser l’application d’authentification' : 'Téléphone perdu ? Utiliser un code de secours')),
          )
        else
          ResendCode(onResend: () => widget.auth.account.resend(c.id)),
        TextButton(onPressed: () => setState(() => _challenge = error = null), child: Text(tr('Retour à la connexion'))),
      ]);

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
                    Text(tr(_challenge == null ? 'Bon retour !' : 'Vérification'),
                            style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w700, letterSpacing: -0.8))
                        .animate()
                        .fadeIn(delay: 150.ms)
                        .slideY(begin: 0.3, curve: Curves.easeOut),
                    const SizedBox(height: 6),
                    Text(_intro,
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
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 250),
                  alignment: Alignment.topCenter,
                  child: _challenge == null ? _loginForm() : _codeForm(_challenge!),
                ),
              ),
            ).animate().fadeIn(delay: 200.ms, duration: 500.ms).slideY(begin: 0.15, curve: Curves.easeOutCubic),
          ),
          Transform.translate(
            offset: const Offset(0, -60),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              // Le cadenas n'est affiché que si l'adresse de l'API est en HTTPS.
              if (_serverUrl.startsWith('https')) ...[AppIcon(Icons.lock_rounded, size: 15, color: SafeLensColors.muted), const SizedBox(width: 6)],
              Text(tr(_serverUrl.startsWith('https') ? 'Connexion chiffrée · SafeLens pour ETAP' : 'SafeLens pour ETAP'), style: TextStyle(color: SafeLensColors.muted, fontSize: 12)),
            ]),
          ),
          if (_challenge == null)
            Transform.translate(
              offset: const Offset(0, -56),
              child: TextButton.icon(
                key: const Key('server'),
                onPressed: _chooseServer,
                icon: const AppIcon(Icons.dns_outlined, size: 17),
                label: Text(
                  ServerAddress.unusable(_serverUrl) ? tr('Choisir le serveur') : tr('Serveur : {0}', [Uri.parse(_serverUrl).authority]),
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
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
      child: const AppIcon(Icons.verified_user_rounded, color: Colors.white, size: 34),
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
          const AppIcon(Icons.translate_rounded, color: Colors.white, size: 18),
          const SizedBox(width: 6),
          Text(settings.lang.label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }
}
