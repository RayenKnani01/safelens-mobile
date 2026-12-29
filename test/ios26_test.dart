import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/core/adaptive.dart';
import 'package:safelens_mobile/core/animate.dart';
import 'package:safelens_mobile/core/glass.dart';
import 'package:safelens_mobile/core/i18n.dart';
import 'package:safelens_mobile/core/lens_row.dart';
import 'package:safelens_mobile/core/motion.dart';
import 'package:safelens_mobile/core/photo_view.dart';
import 'package:safelens_mobile/core/sheets.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/core/ui.dart';
import 'package:safelens_mobile/features/home/home_screen.dart';

import 'look_test.dart' show Reports, signedIn;

/// Gestes et réglages d'accessibilité de l'iPhone (iOS 26), à la taille d'un iPhone 15.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AppSettings.instance.reset();
    SafeLensColors.dark = false;
    Transparency.reduced.value = false;
  });

  Future<void> show(WidgetTester t, Widget home, {TextDirection dir = TextDirection.ltr}) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    t.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1
      ..padding = const FakeViewPadding(top: 59, bottom: 34);
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: SafeLensTheme.light, home: Directionality(textDirection: dir, child: home)));
    await t.pump();
  }

  void ios(String name, Future<void> Function(WidgetTester t) body) => testWidgets(name, (t) async {
        try {
          await body(t);
        } finally {
          await t.pumpWidget(const SizedBox());
          debugDefaultTargetPlatformOverride = null;
        }
      });

  void still(WidgetTester t) {
    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(reduceMotion: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }

  Widget lens({required ValueNotifier<int> at, int count = 4}) => Scaffold(
        body: Center(
          child: SizedBox(
            width: 320,
            height: 60,
            child: ValueListenableBuilder<int>(
              valueListenable: at,
              builder: (_, i, __) => LensRow(
                count: count,
                index: i,
                onChanged: (v) => at.value = v,
                lens: const ColoredBox(key: Key('lens'), color: Colors.orange),
                builder: (_, k, near) => Center(child: Text('t$k')),
              ),
            ),
          ),
        ),
      );

  double middle(WidgetTester t) => t.getCenter(find.byKey(const Key('lens'))).dx;

  for (final dir in TextDirection.values) {
    ios('la pastille va à la case touchée, sans saut (${dir.name})', (t) async {
      final at = ValueNotifier(0);
      await show(t, lens(at: at), dir: dir);
      final from = middle(t), to = t.getCenter(find.text('t3')).dx;
      await t.tap(find.text('t3'));
      expect(at.value, 3);
      await t.pump();
      await t.pump(const Duration(milliseconds: 60));
      final way = middle(t);
      expect((way - from).abs(), greaterThan(1), reason: 'elle est partie');
      expect((way - to).abs(), greaterThan(1), reason: 'elle n’a pas sauté');
      await t.pumpAndSettle();
      expect(middle(t), closeTo(to, 0.5));
    });

    ios('la pastille suit le doigt et garde le point saisi (${dir.name})', (t) async {
      final at = ValueNotifier(1);
      await show(t, lens(at: at), dir: dir);
      final start = middle(t);
      final way = t.getCenter(find.text('t2')).dx > start ? 1.0 : -1.0;
      final g = await t.startGesture(Offset(start + 12, t.getCenter(find.text('t1')).dy));
      await g.moveBy(Offset(25 * way, 0)); // le sens est reconnu
      await t.pump();
      final a = middle(t);
      await g.moveBy(Offset(20 * way, 0));
      await t.pump();
      expect(middle(t) - a, closeTo(20 * way, 0.6), reason: 'un pour un');
      expect(at.value, 1, reason: 'rien n’est choisi avant de lâcher');
      await g.moveBy(Offset(25 * way, 0));
      await t.pump(const Duration(milliseconds: 200)); // arrêt : pas de vitesse
      await g.up();
      await t.pumpAndSettle();
      expect(at.value, 2);
      expect(middle(t), closeTo(t.getCenter(find.text('t2')).dx, 0.5));
    });
  }

  ios('lancée, la pastille va plus loin que le doigt', (t) async {
    final at = ValueNotifier(0);
    await show(t, lens(at: at));
    await t.flingFrom(t.getCenter(find.text('t0')), const Offset(50, 0), 1600);
    await t.pumpAndSettle();
    expect(at.value, greaterThan(1));
  });

  ios('au bord, elle résiste puis revient', (t) async {
    final at = ValueNotifier(0);
    await show(t, lens(at: at));
    final home = middle(t);
    final g = await t.startGesture(Offset(home, t.getCenter(find.text('t0')).dy));
    await g.moveBy(const Offset(-30, 0));
    await g.moveBy(const Offset(-60, 0));
    await t.pump();
    expect(middle(t), lessThan(home));
    expect(home - middle(t), lessThan(40), reason: 'moins loin que le doigt');
    await t.pump(const Duration(milliseconds: 200));
    await g.up();
    await t.pumpAndSettle();
    expect(at.value, 0);
    expect(middle(t), closeTo(home, 0.5));
  });

  ios('Réduire les animations : la pastille change de case sans glisser', (t) async {
    still(t);
    final at = ValueNotifier(0);
    await show(t, lens(at: at));
    await t.tap(find.text('t2'));
    await t.pump();
    expect(middle(t), closeTo(t.getCenter(find.text('t2')).dx, 0.5));
  });

  ios('Réduire les animations : les apparitions gardent le fondu, sans mouvement', (t) async {
    Widget page() => Scaffold(body: const Text('bonjour').animate().fadeIn(duration: 300.ms).slideY(begin: 2));
    await show(t, page());
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byType(SlideTransition).evaluate().isNotEmpty, isTrue);
    await t.pumpWidget(const SizedBox());
    still(t);
    expect(Motion.still, isTrue);
    await show(t, page());
    final y = t.getTopLeft(find.text('bonjour')).dy;
    expect(find.descendant(of: find.byType(Animate), matching: find.byType(SlideTransition)), findsNothing);
    expect(find.descendant(of: find.byType(Animate), matching: find.byType(FadeTransition)), findsOneWidget);
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text('bonjour')).dy, y);
  });

  ios('Réduire la transparence : le verre devient plein', (t) async {
    await show(t, const Scaffold(body: Glass(child: SizedBox(width: 60, height: 60))));
    expect(find.byType(BackdropFilter), findsOneWidget);
    Transparency.reduced.value = true;
    await t.pump();
    expect(find.byType(BackdropFilter), findsNothing);
    final box = t.widget<ColoredBox>(find.descendant(of: find.byType(Glass), matching: find.byType(ColoredBox)));
    expect(box.color.a, 1);
  });

  ios('Augmenter le contraste : verre plein aussi', (t) async {
    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(highContrast: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await show(t, const Scaffold(body: Glass(child: SizedBox(width: 60, height: 60))));
    expect(find.byType(BackdropFilter), findsNothing);
  });

  test('texte lisible sur le verre, même au-dessus d’une photo noire ou blanche', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    double ratio(Color a, Color b) {
      final x = a.computeLuminance(), y = b.computeLuminance();
      return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
    }

    for (final dark in [false, true]) {
      SafeLensColors.dark = dark;
      for (final under in [Colors.black, Colors.white, SafeLensColors.background, SafeLensColors.card]) {
        for (final thick in [false, true]) {
          final glass = Color.alphaBlend(Glass.fill(thick: thick, solid: false), under);
          expect(ratio(SafeLensColors.ink, glass), greaterThanOrEqualTo(4.5), reason: 'sombre $dark, épais $thick, sur $under');
          if (thick) expect(ratio(SafeLensColors.stop, Color.alphaBlend(SafeLensColors.field, glass)), greaterThanOrEqualTo(4.5), reason: 'action irréversible, sombre $dark, sur $under');
        }
      }
      for (final under in [SafeLensColors.background, SafeLensColors.card]) {
        final tab = Color.alphaBlend(SafeLensColors.lens, Color.alphaBlend(Glass.fill(thick: false, solid: false), under));
        expect(ratio(SafeLensColors.onLens, tab), greaterThanOrEqualTo(4.5), reason: 'onglet choisi, sombre $dark, sur $under');
      }
    }
    SafeLensColors.dark = false;
    debugDefaultTargetPlatformOverride = null;
  });

  ios('photo : relâchée trop tôt, elle revient en glissant', (t) async {
    await show(t, const PhotoView(url: 'http://127.0.0.1/x.jpg', headers: {}));
    t.takeException();
    final photo = find.byType(InteractiveViewer);
    final top = t.getTopLeft(photo).dy;
    final g = await t.startGesture(const Offset(190, 400));
    for (var i = 0; i < 6; i++) {
      await g.moveBy(const Offset(0, 14));
      await t.pump(const Duration(milliseconds: 16));
    }
    await t.pump(const Duration(milliseconds: 200));
    final pulled = t.getTopLeft(photo).dy;
    expect(pulled, greaterThan(top + 20));
    await g.up();
    await t.pump();
    await t.pump(const Duration(milliseconds: 40));
    final back = t.getTopLeft(photo).dy;
    expect(back, lessThan(pulled));
    expect(back, greaterThan(top + 2), reason: 'pas de saut');
    await t.pumpAndSettle();
    expect(t.getTopLeft(photo).dy, closeTo(top, 0.5));
    t.takeException();
  });

  ios('le menu sort du bouton touché et se ferme en touchant à côté', (t) async {
    String? got = 'rien';
    await show(
        t,
        Scaffold(
          body: Align(
            alignment: const Alignment(0.8, -0.5),
            child: Builder(
              builder: (from) => TextButton(
                onPressed: () async => got = await chooseAction<String>(from, from: from, [(value: 'a', label: 'Prendre une photo', icon: null), (value: 'b', label: 'Choisir', icon: null)]),
                child: const Text('Photo'),
              ),
            ),
          ),
        ));
    final button = t.getRect(find.byType(TextButton));
    await t.tap(find.text('Photo'));
    await t.pumpAndSettle();
    final menu = t.getRect(find.byType(GlassMenu<String>));
    expect(menu.top, greaterThanOrEqualTo(button.bottom));
    expect(menu.top - button.bottom, lessThan(12));
    expect(menu.right, lessThanOrEqualTo(393 - 16));
    expect(find.text('Annuler'), findsNothing);
    await t.tapAt(const Offset(20, 800));
    await t.pumpAndSettle();
    expect(got, isNull);
    await t.tap(find.text('Photo'));
    await t.pumpAndSettle();
    await t.tap(find.text('Choisir'));
    await t.pumpAndSettle();
    expect(got, 'b');
  });

  ios('feuille détachée des bords, au-dessus du clavier', (t) async {
    await show(t, Scaffold(body: Center(child: Builder(builder: (c) => TextButton(onPressed: () => openSheet<void>(c, const SheetBody(title: 'Refuser', children: [TextField(), SizedBox(height: 40)])), child: const Text('ouvrir'))))));
    await t.tap(find.text('ouvrir'));
    await t.pumpAndSettle();
    var sheet = t.getRect(find.descendant(of: find.byType(GlassSheet), matching: find.byType(Glass)));
    expect(sheet.left, 8);
    expect(sheet.right, 393 - 8);
    expect(sheet.bottom, 852 - 8);
    t.view.viewInsets = const FakeViewPadding(bottom: 336);
    await t.pumpAndSettle();
    sheet = t.getRect(find.descendant(of: find.byType(GlassSheet), matching: find.byType(Glass)));
    expect(sheet.bottom, 852 - 336 - 8);
    expect(t.getRect(find.byType(TextField)).bottom, lessThan(sheet.bottom));
  });

  for (final lang in AppLang.values) {
    ios('question en grand texte : les boutons ne débordent pas (${lang.name})', (t) async {
      AppSettings.instance.reset();
      AppSettings.instance.setLang(lang).ignore(); // sans attendre : le stockage du téléphone n'existe pas ici
      t.platformDispatcher.textScaleFactorTestValue = 1.25;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      bool? got;
      await show(t, Scaffold(body: Center(child: Builder(builder: (c) => TextButton(onPressed: () async => got = await confirmDialog(c, title: tr('Fausse alerte ?'), text: tr('L’alerte s’arrête pour tout le monde.'), action: tr('C’est une fausse alerte'), danger: true), child: const Text('ouvrir'))))),
          dir: lang.rtl ? TextDirection.rtl : TextDirection.ltr);
      await t.tap(find.text('ouvrir'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.tap(find.text(tr('Annuler')));
      await t.pumpAndSettle();
      expect(got, isFalse);
    });
  }

  Widget long() => Scaffold(body: CustomScrollView(physics: const BouncingScrollPhysics(), slivers: [const LargeTitle(title: 'Inspections', subtitle: '3 à faire'), SliverList.builder(itemCount: 40, itemBuilder: (_, i) => SizedBox(height: 60, child: Text('ligne $i')))]));

  ios('page ouverte : le grand titre passe sous la barre et réapparaît en petit ; retour par le bouton', (t) async {
    await show(t, Scaffold(body: Center(child: Builder(builder: (c) => TextButton(onPressed: () => Navigator.push(c, appRoute<void>((_) => long())), child: const Text('ouvrir'))))));
    await t.tap(find.text('ouvrir'));
    await t.pumpAndSettle();
    expect(find.text('Inspections'), findsOneWidget);
    expect(find.byType(EdgeFade), findsNothing);
    final back = find.byType(GlassButton);
    expect(t.getSize(back), const Size(44, 44));
    await t.drag(find.text('ligne 4'), const Offset(0, -400));
    await t.pumpAndSettle();
    expect(find.byType(EdgeFade), findsOneWidget);
    final small = find.text('Inspections').evaluate().map((e) => t.getCenter(find.byElementPredicate((x) => x == e)).dx);
    expect(small, contains(closeTo(393 / 2, 2)), reason: 'au centre');
    await t.drag(find.text('ligne 12'), const Offset(0, 900)); // tiré au-delà du haut
    await t.pump(const Duration(milliseconds: 16));
    expect(t.takeException(), isNull);
    await t.pumpAndSettle();
    expect(find.byType(EdgeFade), findsNothing);
    await t.tap(back);
    await t.pumpAndSettle();
    expect(find.text('ouvrir'), findsOneWidget);
  });

  ios('onglet : le grand titre partage la ligne des boutons et y reste', (t) async {
    await show(t, long());
    final y = t.getCenter(find.text('Inspections')).dy;
    expect(y, inInclusiveRange(59, 59 + 54));
    expect(find.byType(GlassButton), findsNothing);
    await t.drag(find.text('ligne 4'), const Offset(0, -400));
    await t.pumpAndSettle();
    expect(find.text('Inspections'), findsOneWidget);
    expect(t.getCenter(find.text('Inspections')).dy, closeTo(y, 0.5));
    expect(find.byType(EdgeFade), findsOneWidget);
  });

  Widget home() => HomeScreen(auth: signedIn(), repository: Reports(), syncEvery: const Duration(days: 1));

  ios('la barre d’onglets se replie en lisant, revient en remontant ou au toucher', (t) async {
    await show(t, home());
    await t.pump(const Duration(seconds: 1));
    final list = find.byType(CustomScrollView);
    double bar() => t.getSize(find.ancestor(of: find.byType(LensRow, skipOffstage: false).last, matching: find.byType(Glass)).first).width;
    final folded = find.byKey(const Key('expand-tabs'));
    final full = bar();
    expect(folded, findsNothing);
    await t.drag(list, const Offset(0, -160));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(folded, findsOneWidget);
    expect(t.getSize(folded).width, lessThan(full / 3));
    await t.tap(folded);
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(folded, findsNothing);
    expect(bar(), closeTo(full, 0.5));
    await t.tap(find.text('Profil'));
    await t.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('look-picker')), findsOneWidget);
  });

  ios('avec des gants, la barre d’onglets reste entière', (t) async {
    AppSettings.instance.setGloves(true).ignore();
    await show(t, home());
    await t.pump(const Duration(seconds: 1));
    await t.drag(find.byType(CustomScrollView), const Offset(0, -160));
    await t.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('expand-tabs')), findsNothing);
  });

  for (final lang in AppLang.values) {
    ios('accueil et profil en grand texte, sans débordement (${lang.name})', (t) async {
      AppSettings.instance.setLang(lang).ignore();
      t.platformDispatcher.textScaleFactorTestValue = 1.25;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await show(t, home(), dir: lang.rtl ? TextDirection.rtl : TextDirection.ltr);
      await t.pump(const Duration(seconds: 1));
      expect(t.takeException(), isNull);
      await t.tap(find.text(tr('Profil')));
      await t.pump(const Duration(seconds: 1));
      expect(t.takeException(), isNull);
      expect(find.byKey(const Key('look-picker')), findsOneWidget);
    });
  }

  test('espace entre les lettres : celui d’Apple, zéro en arabe et sur Android', () {
    expect(SafeLensTheme.tracking(17), 0);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(SafeLensTheme.tracking(17), lessThan(0));
    expect(SafeLensTheme.tracking(34), greaterThan(0));
    AppSettings.instance.setLang(AppLang.ar).ignore();
    expect(SafeLensTheme.tracking(17), 0);
    AppSettings.instance.reset();
    debugDefaultTargetPlatformOverride = null;
  });

  test('le ressort des menus part de 0, finit à 1 et ne dépasse pas', () {
    const c = SpringCurve();
    expect(c.transform(0), 0);
    expect(c.transform(1), 1);
    var last = 0.0;
    for (var i = 1; i <= 100; i++) {
      final v = c.transform(i / 100);
      expect(v, inInclusiveRange(last, 1.0));
      last = v;
    }
    expect(ui.lerpDouble(0, 1, last), 1);
  });
}
