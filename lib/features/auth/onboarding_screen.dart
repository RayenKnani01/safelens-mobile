import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../core/adaptive.dart';
import '../../core/icons.dart';
import '../../core/i18n.dart';

import '../../core/motion.dart';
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
  const _Page(this.title, this.text, this.badge, this.badgeText, this.icon, this.color, this.photo, this.dust);

  final String title;
  final String text;
  final String badge;
  final String badgeText;
  final IconData icon;
  final Color color;
  final String photo;
  final Dust dust;
}

List<_Page> get _pages => [
  _Page(tr('Inspectez.\nSignalez.\nProtégez.'), tr('Une photo, une note vocale : votre rapport est presque prêt.'),
      tr('Rapport prêt'), tr('en quelques secondes'), Icons.task_alt_rounded, SafeLensColors.violet, Photos.tallPumpjack, Dust.sand),
  _Page(tr('Parlez dans\nvotre langue.'), tr('Arabe, français ou anglais : la note est transcrite et le rapport est rédigé automatiquement.'),
      tr('Note vocale transcrite'), 'العربية · Français · English', Icons.translate_rounded, SafeLensColors.pink, Photos.tallPlatform, Dust.embers),
  _Page(tr('Suivez chaque\naction.'), tr('Du signalement à la clôture, voyez où en est chaque incident, en temps réel.'),
      tr('Incident clôturé'), tr('preuve photo à l’appui'), Icons.verified_rounded, SafeLensColors.teal, Photos.tallFlare, Dust.embers),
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
    final last = _page == _pages.length - 1;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: SafeLensColors.night,
        body: Stack(fit: StackFit.expand, children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 700),
            child: PhotoBackdrop(
              key: ValueKey(p.photo),
              photo: p.photo,
              dust: p.dust,
              overlay: SafeLensGradients.photoTall,
              parallax: false,
            ),
          ),
          SafeArea(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 10, 12, 0),
                child: Row(children: [
                  Expanded(
                    child: Text(tr('SAFELENS · ETAP'),
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13, letterSpacing: 1)),
                  ),
                  TextButton(
                    onPressed: widget.onDone,
                    child: Text(tr('Passer'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  ),
                ]),
              ),
              Expanded(
                child: PageView.builder(
                  controller: _controller,
                  itemCount: _pages.length,
                  onPageChanged: (i) => setState(() => _page = i),
                  itemBuilder: (_, i) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 26),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.end, children: [
                      _FloatingCard(_pages[i]),
                      const SizedBox(height: 22),
                      Text(_pages[i].title,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 36, height: 1.15, fontWeight: FontWeight.w700, letterSpacing: -0.8)),
                      const SizedBox(height: 12),
                      Text(_pages[i].text, style: const TextStyle(fontSize: 16, height: 1.45, color: Color(0xE6FFFFFF))),
                      const SizedBox(height: 28),
                    ].animate(interval: 90.ms).fadeIn(duration: 420.ms).slideY(begin: 0.18, curve: Curves.easeOutCubic)),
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
                        margin: const EdgeInsetsDirectional.only(end: 6),
                        width: i == _page ? 28 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: i == _page ? SafeLensColors.orange : Colors.white.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                  ]),
                  const SizedBox(height: 20),
                  GradientButton(
                    key: const Key('onboarding-next'),
                    label: last ? tr('Commencer') : tr('Suivant'),
                    icon: last ? Icons.arrow_forward_rounded : null,
                    onPressed: _next,
                  ),
                ]),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _FloatingCard extends StatelessWidget {
  const _FloatingCard(this.page);

  final _Page page;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(10, 10, 16, 10),
        decoration: BoxDecoration(color: SafeLensColors.card, borderRadius: BorderRadius.circular(18), boxShadow: SafeLensShadows.card),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(color: SafeLensColors.readable(page.color), borderRadius: BorderRadius.circular(12)),
            child: AppIcon(page.icon, color: Colors.white, size: 18),
          ),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(page.badge, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            Text(page.badgeText, style: TextStyle(color: SafeLensColors.muted, fontSize: 12)),
          ]),
        ]),
      );
}
