import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../core/i18n.dart';

import '../../core/theme.dart';
import '../../core/ui.dart';

/// Retient si l'écran d'accueil a déjà été vu.
class OnboardingPrefs {
  OnboardingPrefs([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'safelens.onboardingSeen';
  final FlutterSecureStorage _storage;

  Future<bool> seen() async {
    try {
      return await _storage.read(key: _key) == '1';
    } catch (_) {
      return false;
    }
  }

  Future<void> markSeen() async {
    try {
      await _storage.write(key: _key, value: '1');
    } catch (_) {}
  }
}

class _Page {
  const _Page(this.title, this.text, this.icon, this.color);

  final String title;
  final String text;
  final IconData icon;
  final Color color;
}

List<_Page> get _pages => [
  _Page(tr('Inspectez.\nSignalez.\nProtégez.'), tr('Une photo, une note vocale : l’IA détecte les dangers et rédige le rapport pour vous.'),
      Icons.auto_awesome, SafeLensColors.violet),
  _Page(tr('Parlez dans\nvotre langue.'), tr('Arabe, français ou anglais : la note est transcrite et le rapport est rédigé automatiquement.'),
      Icons.translate_rounded, SafeLensColors.pink),
  _Page(tr('Suivez chaque\naction.'), tr('Du signalement à la clôture, voyez où en est chaque incident, en temps réel.'),
      Icons.verified_rounded, SafeLensColors.teal),
];

/// Présentation de l'application, avant la première connexion.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _next() {
    if (_page < _pages.length - 1) {
      _controller.nextPage(duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
    } else {
      widget.onDone();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _pages[_page];
    return Scaffold(
      body: AnimatedContainer(
        duration: const Duration(milliseconds: 500),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color.lerp(Colors.white, p.color, 0.12)!, const Color(0xFFFFF4EE)],
          ),
        ),
        child: SafeArea(
          child: Column(children: [
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: widget.onDone, child: Text(tr('Passer'))),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Stack(clipBehavior: Clip.none, children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(36),
                  child: Image.asset('assets/images/onboarding_hero.jpg', fit: BoxFit.cover, height: 320, width: double.infinity),
                )
                    .animate()
                    .fadeIn(duration: 600.ms)
                    .scale(begin: const Offset(0.94, 0.94), curve: Curves.easeOutBack, duration: 700.ms),
                Positioned(
                  right: -6,
                  bottom: -22,
                  child: _FloatingCard(icon: p.icon, color: p.color)
                      .animate(onPlay: (c) => c.repeat(reverse: true))
                      .moveY(begin: 0, end: -8, duration: 1600.ms, curve: Curves.easeInOut),
                ),
              ]),
            ),
            const SizedBox(height: 36),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: _pages.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (_, i) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 26),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('SAFELENS · ETAP'),
                        style: const TextStyle(color: SafeLensColors.orange, fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 1)),
                    const SizedBox(height: 10),
                    Text(_pages[i].title,
                        style: const TextStyle(fontSize: 32, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.8)),
                    const SizedBox(height: 12),
                    Text(_pages[i].text, style: const TextStyle(fontSize: 15, height: 1.45, color: SafeLensColors.muted)),
                  ]).animate(key: ValueKey(i)).fadeIn(duration: 400.ms).slideX(begin: 0.08, curve: Curves.easeOut),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
              child: Column(children: [
                Row(children: [
                  for (var i = 0; i < _pages.length; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      margin: const EdgeInsets.only(right: 6),
                      width: i == _page ? 28 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: i == _page ? SafeLensColors.orange : SafeLensColors.line,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                ]),
                const SizedBox(height: 20),
                GradientButton(
                  key: const Key('onboarding-next'),
                  label: _page == _pages.length - 1 ? tr('Commencer') : tr('Suivant'),
                  icon: _page == _pages.length - 1 ? Icons.arrow_forward_rounded : null,
                  onPressed: _next,
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _FloatingCard extends StatelessWidget {
  const _FloatingCard({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(10, 10, 16, 10),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), boxShadow: SafeLensShadows.card),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(gradient: SafeLensGradients.ai, borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: Colors.white, size: 18),
          ),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Rapport rédigé par l’IA'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            Text(tr('en quelques secondes'), style: const TextStyle(color: SafeLensColors.muted, fontSize: 12)),
          ]),
        ]),
      );
}
