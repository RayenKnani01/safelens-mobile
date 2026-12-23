import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/device.dart';
import '../../core/i18n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'account_api.dart';
import 'auth_controller.dart';
import 'auth_widgets.dart';

void _notice(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));

String _when(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)} ${two(d.hour)}:${two(d.minute)}';
}

/// Mon compte : nom, adresse, mot de passe, double vérification et appareils connectés.
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key, required this.auth});

  final AuthController auth;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  List<SessionInfo>? _sessions;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    widget.auth.addListener(_closeIfSignedOut);
  }

  @override
  void dispose() {
    widget.auth.removeListener(_closeIfSignedOut);
    super.dispose();
  }

  /// Session fermée depuis un autre appareil : on rend la place à l'écran de connexion.
  void _closeIfSignedOut() {
    if (mounted && widget.auth.status == AuthStatus.unauthenticated) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Future<void> _load() async {
    try {
      final s = await widget.auth.account.sessions();
      if (!mounted) return;
      setState(() {
        _sessions = s;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) await _load();
  }

  Future<void> _close(String question, Future<void> Function() action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(question),
        content: Text(tr('Il redemandera un code à la prochaine connexion.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Annuler'))),
          TextButton(key: const Key('confirm'), onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Déconnecter'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await action();
      await _load();
    } catch (e) {
      if (mounted) _notice(context, e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = widget.auth;
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _load,
        edgeOffset: 160,
        child: ListenableBuilder(
          listenable: auth,
          builder: (context, _) {
            final u = auth.user;
            final others = _sessions?.where((s) => !s.current).length ?? 0;
            return CustomScrollView(slivers: [
              PhotoAppBar(title: tr('Mon compte'), subtitle: tr('Nom, mot de passe, appareils connectés'), photo: Photos.dunes),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                sliver: SliverList.list(children: [
                  _Row(Icons.person_outline_rounded, SafeLensColors.violet, tr('Nom complet'), u?.fullName ?? '', () => _open(NameScreen(auth: auth))),
                  _Row(Icons.mail_outline_rounded, SafeLensColors.sky, tr('Adresse e-mail'), u?.email ?? '', () => _open(EmailScreen(auth: auth))),
                  _Row(Icons.lock_outline_rounded, SafeLensColors.orange, tr('Mot de passe'), '••••••••', () => _open(PasswordScreen(auth: auth))),
                  _Row(Icons.phonelink_lock_rounded, SafeLensColors.teal, tr('Application d’authentification'),
                      tr(u?.totpEnabled == true ? 'Activée' : 'Désactivée'), () => _open(TotpScreen(auth: auth))),
                  const SizedBox(height: 12),
                  SectionTitle(tr('Appareils connectés'),
                      action: others > 0 ? tr('Déconnecter les autres') : null,
                      onAction: () => _close('${tr('Déconnecter les autres')} ?', auth.account.closeOthers)),
                  const SizedBox(height: 10),
                  if (_sessions == null && _error == null) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
                  if (_error != null) EmptyState(icon: Icons.wifi_off_rounded, text: _error!, action: tr('Réessayer'), onAction: _load),
                  for (final s in _sessions ?? const <SessionInfo>[])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AppCard(
                        child: Row(children: [
                          SoftIcon(s.mobile ? Icons.smartphone_rounded : Icons.computer_rounded, color: SafeLensColors.muted, background: SafeLensColors.background),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(s.deviceName, style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text(s.current ? tr('Cet appareil') : tr('Vu le {0}', [_when(s.lastSeenAt)]),
                                  style: const TextStyle(color: SafeLensColors.muted, fontSize: 13)),
                            ]),
                          ),
                          if (!s.current)
                            IconButton(
                              tooltip: tr('Déconnecter'),
                              icon: const Icon(Icons.logout_rounded, color: SafeLensColors.red),
                              onPressed: () => _close(tr('Déconnecter {0} ?', [s.deviceName]), () => auth.account.closeSession(s.id)),
                            ),
                        ]),
                      ),
                    ),
                ]),
              ),
            ]);
          },
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.icon, this.color, this.label, this.value, this.onTap);

  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: AppCard(
          onTap: onTap,
          child: Row(children: [
            SoftIcon(icon, color: color, background: color.withValues(alpha: 0.12)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: const TextStyle(color: SafeLensColors.muted, fontSize: 13)),
                Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
            ),
            const Icon(Icons.chevron_right_rounded, color: SafeLensColors.muted),
          ]),
        ),
      );
}

/// Page d'un seul réglage : titre, carte, bouton.
class _FormPage extends StatelessWidget {
  const _FormPage({required this.title, required this.formKey, required this.children});

  final String title;
  final GlobalKey<FormState> formKey;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: Form(
          key: formKey,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            AppCard(padding: const EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
          ]),
        ),
      );
}

class NameScreen extends StatefulWidget {
  const NameScreen({super.key, required this.auth});

  final AuthController auth;

  @override
  State<NameScreen> createState() => _NameScreenState();
}

class _NameScreenState extends State<NameScreen> with FormRunner {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.auth.user?.fullName ?? '');

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (await run(() async => widget.auth.updateUser(await widget.auth.account.rename(_name.text.trim()))) && mounted) {
      _notice(context, tr('Profil enregistré'));
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => _FormPage(title: tr('Nom complet'), formKey: _formKey, children: [
        TextFormField(
          key: const Key('name'),
          controller: _name,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(labelText: tr('Nom complet')),
          validator: (v) => (v ?? '').trim().length < 2 ? tr('Saisissez votre nom complet') : null,
        ),
        FormError(error),
        const SizedBox(height: 20),
        GradientButton(key: const Key('submit'), label: tr('Enregistrer'), busy: busy, onPressed: _save),
      ]);
}

class PasswordScreen extends StatefulWidget {
  const PasswordScreen({super.key, required this.auth});

  final AuthController auth;

  @override
  State<PasswordScreen> createState() => _PasswordScreenState();
}

class _PasswordScreenState extends State<PasswordScreen> with FormRunner {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (await run(() => widget.auth.account.changePassword(_current.text, _next.text)) && mounted) {
      _notice(context, '${tr('Mot de passe changé')}. ${tr('Vos autres appareils ont été déconnectés')}');
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => _FormPage(title: tr('Changer le mot de passe'), formKey: _formKey, children: [
        Text(tr('Vos autres appareils seront déconnectés.'), style: const TextStyle(color: SafeLensColors.muted)),
        const SizedBox(height: 16),
        PasswordField(key: const Key('current'), controller: _current, label: tr('Mot de passe actuel')),
        const SizedBox(height: 14),
        PasswordField(key: const Key('next'), controller: _next, label: tr('Nouveau mot de passe'), isNew: true, onSubmitted: _save),
        FormError(error),
        const SizedBox(height: 20),
        GradientButton(key: const Key('submit'), label: tr('Changer le mot de passe'), busy: busy, onPressed: _save),
      ]);
}

class EmailScreen extends StatefulWidget {
  const EmailScreen({super.key, required this.auth});

  final AuthController auth;

  @override
  State<EmailScreen> createState() => _EmailScreenState();
}

class _EmailScreenState extends State<EmailScreen> with FormRunner {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  Challenge? _challenge;

  @override
  void dispose() {
    for (final c in [_email, _password, _code]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _start() async {
    if (!_formKey.currentState!.validate()) return;
    await run(() async => _challenge = await widget.auth.account.changeEmail(_email.text.trim(), _password.text));
  }

  Future<void> _confirm(String code) async {
    if (await run(() async => widget.auth.updateUser(await widget.auth.account.verifyEmail(_challenge!.id, code)))) {
      if (!mounted) return;
      _notice(context, tr('Adresse changée'));
      Navigator.pop(context);
    } else {
      _code.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _challenge;
    return _FormPage(
      title: tr('Adresse e-mail'),
      formKey: _formKey,
      children: c == null
          ? [
              EmailField(key: const Key('email'), controller: _email, label: tr('Nouvelle adresse e-mail')),
              const SizedBox(height: 14),
              PasswordField(key: const Key('current'), controller: _password, label: tr('Mot de passe actuel'), onSubmitted: _start),
              FormError(error),
              const SizedBox(height: 20),
              GradientButton(key: const Key('submit'), label: tr('Recevoir le code'), busy: busy, onPressed: _start),
            ]
          : [
              Text(tr('Un code a été envoyé à {0}. Il expire dans 10 minutes.', [c.emailHint]), style: const TextStyle(height: 1.4)),
              const SizedBox(height: 16),
              CodeField(controller: _code, onComplete: _confirm),
              FormError(error),
              const SizedBox(height: 16),
              GradientButton(label: tr('Valider'), busy: busy, onPressed: () => _confirm(_code.text)),
              const SizedBox(height: 14),
              ResendCode(onResend: () => widget.auth.account.resend(c.id)),
            ],
    );
  }
}

/// Activation, codes de secours et retrait de l'application d'authentification.
class TotpScreen extends StatefulWidget {
  const TotpScreen({super.key, required this.auth});

  final AuthController auth;

  @override
  State<TotpScreen> createState() => _TotpScreenState();
}

class _TotpScreenState extends State<TotpScreen> with FormRunner {
  final _formKey = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _code = TextEditingController();
  ({String secret, String url})? _setup;
  List<String>? _recovery;
  bool _copied = false;

  @override
  void dispose() {
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  AccountApi get _account => widget.auth.account;

  Future<void> _start() async {
    if (!_formKey.currentState!.validate()) return;
    await run(() async {
      _setup = await _account.setupTotp(_password.text);
      _password.clear();
    });
  }

  Future<void> _enable(String code) async {
    final ok = await run(() async {
      _recovery = await _account.enableTotp(code);
      final u = widget.auth.user;
      if (u != null) widget.auth.updateUser(u.withTotp(true));
    });
    if (!ok) _code.clear();
  }

  Future<void> _disable() async {
    if (!_formKey.currentState!.validate()) return;
    if (await run(() => _account.disableTotp(_password.text)) && mounted) {
      final u = widget.auth.user;
      if (u != null) widget.auth.updateUser(u.withTotp(false));
      Navigator.pop(context);
    }
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) setState(() => _copied = true);
  }

  Widget _box(String text) => Container(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 6, 6),
        decoration: BoxDecoration(color: SafeLensColors.background, borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          Expanded(
            child: SelectableText(text,
                textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: 1, height: 1.5)),
          ),
          TextButton(onPressed: () => _copy(text), child: Text(tr(_copied ? 'Copié' : 'Copier'))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final on = widget.auth.user?.totpEnabled == true;
    final recovery = _recovery;
    final setup = _setup;
    return _FormPage(
      title: tr(recovery != null ? 'Codes de secours' : 'Application d’authentification'),
      formKey: _formKey,
      children: recovery != null
          ? [
              Text(tr('Notez ces codes maintenant : ils ne seront plus affichés. Chacun remplace une fois le téléphone perdu.'), style: const TextStyle(height: 1.45)),
              const SizedBox(height: 16),
              _box(recovery.join('\n')),
              const SizedBox(height: 20),
              GradientButton(key: const Key('done'), label: tr('C’est noté'), onPressed: () => Navigator.pop(context)),
            ]
          : setup != null
              ? [
                  Text(tr('1. Installez une application gratuite, par exemple Google Authenticator.\n2. Ajoutez SafeLens avec le bouton ou la clé.\n3. Saisissez le code affiché.'),
                      style: const TextStyle(height: 1.6)),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                    icon: const Icon(Icons.open_in_new_rounded),
                    label: Text(tr('Ajouter à mon application')),
                    onPressed: () async {
                      if (!await Device.openAuthenticator(setup.url) && context.mounted) {
                        _notice(context, tr('Aucune application d’authentification trouvée. Installez-en une ou copiez la clé.'));
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  _box(setup.secret.replaceAllMapped(RegExp('.{4}'), (m) => '${m[0]} ').trim()),
                  const SizedBox(height: 16),
                  CodeField(controller: _code, onComplete: _enable),
                  FormError(error),
                  const SizedBox(height: 16),
                  GradientButton(label: tr('Activer'), busy: busy, onPressed: () => _enable(_code.text)),
                ]
              : [
                  Text(tr(on ? 'Le code vient de votre application à chaque nouvel appareil.' : 'Plus sûr que l’e-mail : le code vient de votre téléphone, même sans réseau.'),
                      style: const TextStyle(height: 1.45)),
                  const SizedBox(height: 16),
                  PasswordField(key: const Key('current'), controller: _password, label: tr('Mot de passe actuel')),
                  FormError(error),
                  const SizedBox(height: 20),
                  GradientButton(key: const Key('submit'), label: tr(on ? 'Désactiver' : 'Activer'), busy: busy, onPressed: on ? _disable : _start),
                ],
    );
  }
}
