import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../core/adaptive.dart';
import '../../core/icons.dart';

import '../../core/i18n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';

export '../../core/forms.dart';

/// Même règle que le serveur.
bool passwordOk(String p) => p.length >= 8 && RegExp(r'\p{L}', unicode: true).hasMatch(p) && RegExp(r'\p{N}', unicode: true).hasMatch(p);

String? emailError(String? v) => (v == null || !RegExp(r'^\S+@\S+\.\S+$').hasMatch(v.trim())) ? tr('Saisissez un e-mail valide') : null;

/// Écran de compte : photo et titre en haut, carte blanche dessous.
class AuthScaffold extends StatelessWidget {
  const AuthScaffold({super.key, required this.title, this.subtitle, required this.children, this.photo = Photos.platform});

  final String title;
  final String? subtitle;
  final String photo;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            GradientHeader(
              photo: photo,
              dust: Dust.embers,
              alignment: const Alignment(0.2, -0.2),
              radius: 36,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 84),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (Navigator.canPop(context)) const BackButton(color: Colors.white) else const SizedBox(height: 48),
                    const SizedBox(height: 14),
                    Text(title, style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.6)),
                    if (subtitle != null) ...[
                      const SizedBox(height: 6),
                      Text(subtitle!, style: const TextStyle(color: Color(0xF2FFFFFF), fontSize: 15, height: 1.4)),
                    ],
                  ]),
                ),
              ),
            ),
            Transform.translate(
              offset: const Offset(0, -60),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: AppCard(
                  radius: 28,
                  padding: const EdgeInsets.all(20),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
                ),
              ).animate().fadeIn(duration: 350.ms).slideY(begin: 0.08, curve: Curves.easeOutCubic),
            ),
          ]),
        ),
      );
}

/// Chiffres arabes (٠١٢) acceptés et convertis.
final _latinDigits = TextInputFormatter.withFunction((_, v) => v.copyWith(
    text: v.text.replaceAllMapped(RegExp('[٠-٩۰-۹]'), (m) {
      final c = m[0]!.codeUnitAt(0);
      return '${c - (c >= 0x6F0 ? 0x6F0 : 0x660)}';
    })));

/// Code à 6 chiffres ; [onComplete] part tout seul au sixième.
class CodeField extends StatelessWidget {
  const CodeField({super.key, required this.controller, this.label, this.onComplete, this.recovery = false});

  final TextEditingController controller;
  final String? label;
  final ValueChanged<String>? onComplete;

  /// Code de secours : lettres et chiffres.
  final bool recovery;

  @override
  Widget build(BuildContext context) => TextField(
        key: const Key('code'),
        controller: controller,
        autofocus: true,
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr, // un code se lit toujours de gauche à droite
        keyboardType: recovery ? TextInputType.visiblePassword : TextInputType.number,
        autofillHints: recovery ? null : const [AutofillHints.oneTimeCode],
        maxLength: recovery ? 12 : 6,
        inputFormatters: recovery ? null : [_latinDigits, FilteringTextInputFormatter.digitsOnly],
        style: TextStyle(fontSize: recovery ? 20 : 26, fontWeight: FontWeight.w700, letterSpacing: recovery ? 2 : 10),
        decoration: InputDecoration(labelText: label ?? tr(recovery ? 'Code de secours' : 'Code à 6 chiffres'), counterText: ''),
        onChanged: (v) {
          if (!recovery && v.length == 6) onComplete?.call(v);
        },
      );
}

/// « Renvoyer le code », possible toutes les 30 secondes.
class ResendCode extends StatefulWidget {
  const ResendCode({super.key, required this.onResend});

  final Future<void> Function() onResend;

  @override
  State<ResendCode> createState() => _ResendCodeState();
}

class _ResendCodeState extends State<ResendCode> {
  Timer? _timer;
  int _wait = 30;
  String? _message;

  @override
  void initState() {
    super.initState();
    _count();
  }

  void _count() {
    _timer?.cancel();
    _wait = 30;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      setState(() => _wait--);
      if (_wait <= 0) t.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _resend() async {
    setState(_count);
    try {
      await widget.onResend();
      if (mounted) setState(() => _message = tr('Nouveau code envoyé.'));
    } catch (e) {
      if (mounted) setState(() => _message = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        if (_message != null) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(_message!, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600))),
        if (_wait > 0)
          Text(tr('Rien reçu ? Regardez les indésirables, ou renvoyez le code dans {0} s.', [_wait]),
              textAlign: TextAlign.center, style: TextStyle(color: SafeLensColors.muted, fontSize: 13, height: 1.4))
        else
          TextButton(key: const Key('resend'), onPressed: _resend, child: Text(tr('Renvoyer le code'))),
      ]);
}

class PasswordField extends StatefulWidget {
  const PasswordField({super.key, required this.controller, this.label, this.isNew = false, this.onSubmitted});

  final TextEditingController controller;
  final String? label;

  /// Nouveau mot de passe : la règle est affichée et vérifiée.
  final bool isNew;
  final VoidCallback? onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: widget.controller,
        obscureText: _obscure,
        autofillHints: [widget.isNew ? AutofillHints.newPassword : AutofillHints.password],
        textInputAction: TextInputAction.done,
        onFieldSubmitted: (_) => widget.onSubmitted?.call(),
        decoration: InputDecoration(
          labelText: widget.label ?? tr('Mot de passe'),
          helperText: widget.isNew ? tr('8 caractères au moins, avec une lettre et un chiffre') : null,
          helperMaxLines: 2,
          errorMaxLines: 2,
          prefixIcon: const AppIcon(Icons.lock_outline_rounded),
          suffixIcon: IconButton(
            tooltip: _obscure ? tr('Afficher') : tr('Masquer'),
            icon: AppIcon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
            onPressed: () => setState(() => _obscure = !_obscure),
          ),
        ),
        validator: (v) => widget.isNew
            ? (passwordOk(v ?? '') ? null : tr('8 caractères au moins, avec une lettre et un chiffre'))
            : ((v == null || v.isEmpty) ? tr('Saisissez votre mot de passe') : null),
      );
}

class EmailField extends StatelessWidget {
  const EmailField({super.key, required this.controller, this.label, this.helper});

  final TextEditingController controller;
  final String? label;
  final String? helper;

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        keyboardType: TextInputType.emailAddress,
        autocorrect: false,
        autofillHints: const [AutofillHints.username],
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(
          labelText: label ?? tr('E-mail professionnel'),
          helperText: helper,
          helperMaxLines: 2,
          prefixIcon: const AppIcon(Icons.mail_outline_rounded),
        ),
        validator: emailError,
      );
}
