import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'i18n.dart';
import 'motion.dart';

/// iPhone : police, barres, listes et icônes d'Apple. Android garde le dessin DerrickSafe.
bool get isIos => defaultTargetPlatform == TargetPlatform.iOS;

/// Palette DerrickSafe. Les couleurs de la marque sont fixes ; textes et surfaces suivent le mode clair ou sombre.
class SafeLensColors {
  /// Mode sombre actif. Fixé par l'application avant de construire les écrans (voir main.dart).
  static bool dark = false;

  // Marque
  static const orange = Color(0xFFFF6B1A);

  /// Bleu pétrole du logo, éclairci : boutons secondaires, icônes, étapes en cours.
  static const brandPetrol = Color(0xFF1B6A7D);
  static const teal = Color(0xFF12C8A2);
  static const amber = Color(0xFFFFB020);
  static const red = Color(0xFFFF4D5E);
  static const sky = Color(0xFF2BA8FF);

  /// Bleu pétrole du logo : fonds et voiles, le même dans les deux modes.
  static const night = Color(0xFF0B3C49);

  /// Fond d'un bouton principal de l'iPhone : texte blanc lisible dans les deux modes.
  static const action = Color(0xFFCB4209);

  /// Onglet choisi, sur la pastille de la barre de verre.
  static Color get onLens => dark ? const Color(0xFFFFA678) : const Color(0xFFAD3604);
  static Color get lens => dark ? const Color(0x2EFFFFFF) : const Color(0x14000000);

  /// Action irréversible, en texte sur le verre : lisible dans les deux modes.
  static Color get stop => dark ? const Color(0xFFFF9AA0) : const Color(0xFFA3122A);

  static Color _pick(Color light, Color darkAndroid, Color lightIos, Color darkIos) =>
      isIos ? (dark ? darkIos : lightIos) : (dark ? darkAndroid : light);

  /// Pétrole en texte ou en icône : éclairci en mode sombre.
  static Color get petrol => dark ? const Color(0xFF7CC4D2) : brandPetrol;

  /// Orange en texte : lien, onglet choisi.
  static Color get accent => dark ? const Color(0xFFFF8A50) : (isIos ? action : orange);

  // Texte et surfaces
  static Color get ink => _pick(const Color(0xFF0A2E38), const Color(0xFFEEF5F6), const Color(0xFF111114), const Color(0xFFF5F5F7));
  static Color get muted => _pick(const Color(0xFF51686F), const Color(0xFF9DB4BA), const Color(0xFF63636A), const Color(0xFFA3A3AB));
  static Color get background => _pick(const Color(0xFFF2F6F7), const Color(0xFF07191F), const Color(0xFFF2F2F7), const Color(0xFF000000));
  static Color get card => _pick(Colors.white, const Color(0xFF0F272F), Colors.white, const Color(0xFF1C1C1E));

  /// Panneau posé au-dessus de l'écran, et champs dans une carte.
  static Color get raised => _pick(Colors.white, const Color(0xFF16343E), const Color(0xFFF2F2F7), const Color(0xFF2C2C2E));
  /// Champ de saisie de l'iPhone : gris translucide, visible sur une carte comme sur le fond de l'écran.
  static Color get field => dark ? const Color(0x3D767680) : const Color(0x1F767680);
  /// Panneau du bas : sur l'iPhone en mode sombre, il se détache du fond noir.
  static Color get sheet => isIos && dark ? card : background;
  static Color get line => _pick(const Color(0xFFDFE8EA), const Color(0xFF23434D), const Color(0xFFDCDCE1), const Color(0xFF38383A));
  static Color get hint => _pick(const Color(0xFF8FA3A9), const Color(0xFF6F8990), const Color(0xFF8E8E93), const Color(0xFF7C7C82));

  // Fonds doux
  static Color _soft(Color c, Color light) => dark ? Color.alphaBlend(c.withValues(alpha: 0.2), card) : light;
  static Color get softPetrol => _soft(brandPetrol, const Color(0xFFE1EEF1));
  static Color get softOrange => _soft(orange, const Color(0xFFFFF0E8));
  static Color get softTeal => _soft(teal, const Color(0xFFE2FAF4));
  static Color get softRed => _soft(red, const Color(0xFFFFE8EB));
  static Color get softAmber => _soft(amber, const Color(0xFFFFF5DC));
  static Color get softSky => _soft(sky, const Color(0xFFE4F4FF));

  /// Texte posé sur [softAmber].
  static Color get onAmber => dark ? const Color(0xFFFFCF7A) : const Color(0xFF9A6200);

  // Anciens noms, gardés pour le code existant
  static const critical = red;
  static const warning = amber;
  static const success = teal;

  /// Version de [c] lisible en texte sur [on] (la carte par défaut) : contraste WCAG AA ≥ 4,5:1.
  /// Foncée sur un fond clair, éclaircie sur un fond sombre.
  static Color readable(Color c, {Color? on}) {
    final back = on ?? card;
    double ratio(Color x) {
      final a = x.computeLuminance(), b = back.computeLuminance();
      return (a > b ? a + 0.05 : b + 0.05) / (a > b ? b + 0.05 : a + 0.05);
    }

    final step = back.computeLuminance() > 0.18 ? -0.03 : 0.03;
    var hsl = HSLColor.fromColor(c);
    while (ratio(hsl.toColor()) < 4.5 && hsl.lightness > 0.05 && hsl.lightness < 0.95) {
      hsl = hsl.withLightness((hsl.lightness + step).clamp(0.0, 1.0));
    }
    return hsl.toColor();
  }
}

class SafeLensGradients {
  /// Bouton principal, bouton « + ».
  static const brand = LinearGradient(colors: [Color(0xFFE0540B), SafeLensColors.action]);

  /// En-têtes d'écran.
  static const hero = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [SafeLensColors.night, SafeLensColors.brandPetrol, Color(0xFF2A8092)],
    stops: [0, 0.6, 1],
  );

  /// Voile posé sur les photos : pétrole du côté du texte, orange à l'opposé, brun entre les deux.
  /// Du pétrole sur un ciel jaune donnerait du vert.
  static const photo = LinearGradient(
    begin: AlignmentDirectional.topStart,
    end: AlignmentDirectional.bottomEnd,
    colors: [Color(0xE60B3C49), Color(0xB31B262C), Color(0x6B3A1E14), Color(0x66FF6B1A)],
    stops: [0, 0.4, 0.78, 1],
  );

  /// Variante sans orange (actions, inspections).
  static const photoPetrol = LinearGradient(
    begin: AlignmentDirectional.topStart,
    end: AlignmentDirectional.bottomEnd,
    colors: [Color(0xE60B3C49), Color(0xB31C2B33), Color(0x8C243640)],
  );

  /// Photo plein écran avec le texte en bas.
  static const photoTall = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xB30B2A33), Color(0x14181A1E), Color(0xA8181C20), Color(0xF2082E39)],
    stops: [0, 0.3, 0.62, 1],
  );

  /// Carte « Nouveau signalement ».
  static const petrol = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [SafeLensColors.night, Color(0xFF14505F), SafeLensColors.brandPetrol],
  );
}

/// Arrondis. iPhone : ceux d'iOS 26, listes très rondes et boutons en gélule, dans l'arrondi de l'écran.
class SafeLensRadius {
  static double get card => isIos ? 26 : 22;
  static double get field => 16;
  static double get button => isIos ? 28 : 18;

  /// Feuille à 8 points du bord : son arrondi suit celui de l'écran.
  static const sheet = 40.0;
}

/// Ombres. Aucune sur iPhone (les cartes se détachent par la couleur) ni en mode sombre, où elles ne se voient pas.
class SafeLensShadows {
  static List<BoxShadow> get card => isIos || SafeLensColors.dark
      ? const []
      : [BoxShadow(color: SafeLensColors.night.withValues(alpha: 0.07), blurRadius: 24, offset: const Offset(0, 8))];

  static List<BoxShadow> glow(Color c) => isIos || SafeLensColors.dark
      ? const []
      : [BoxShadow(color: c.withValues(alpha: 0.38), blurRadius: 28, spreadRadius: -4, offset: const Offset(0, 12))];
}

/// Champ de l'iPhone : le titre reste dans le champ, au-dessus du texte, au lieu de couper le bord.
class InsetFieldBorder extends OutlineInputBorder {
  const InsetFieldBorder({super.borderSide, super.borderRadius});

  @override
  bool get isOutline => false;

  @override
  InsetFieldBorder copyWith({BorderSide? borderSide, BorderRadius? borderRadius, double? gapPadding}) =>
      InsetFieldBorder(borderSide: borderSide ?? this.borderSide, borderRadius: borderRadius ?? this.borderRadius);

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is InsetFieldBorder ? _mix(a, this, t) : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => b is InsetFieldBorder ? _mix(this, b, t) : super.lerpTo(b, t);

  static InsetFieldBorder _mix(InsetFieldBorder a, InsetFieldBorder b, double t) =>
      InsetFieldBorder(borderSide: BorderSide.lerp(a.borderSide, b.borderSide, t), borderRadius: BorderRadius.lerp(a.borderRadius, b.borderRadius, t)!);

  @override
  void paint(Canvas canvas, Rect rect, {double? gapStart, double gapExtent = 0, double gapPercentage = 0, TextDirection? textDirection}) =>
      super.paint(canvas, rect, textDirection: textDirection);
}

/// Contour d'un champ selon le téléphone.
InputBorder fieldBorder(Color c, double width) {
  final side = BorderSide(color: c, width: width), radius = BorderRadius.circular(SafeLensRadius.field);
  return isIos ? InsetFieldBorder(borderSide: side, borderRadius: radius) : OutlineInputBorder(borderSide: side, borderRadius: radius);
}

class SafeLensTheme {
  /// Android : Plus Jakarta Sans. iPhone : la police du système (San Francisco).
  static String? get font => isIos ? 'CupertinoSystemText' : 'PlusJakartaSans';

  /// Grands titres de l'iPhone : le dessin de San Francisco fait pour les grandes tailles.
  static String? get display => isIos ? 'CupertinoSystemDisplay' : font;

  /// Espace entre les lettres selon la taille, comme les textes d'Apple. Zéro en arabe : il casserait les lettres liées.
  static double tracking(double size) {
    if (!isIos || AppSettings.instance.lang == AppLang.ar) return 0;
    return switch (size) { >= 28 => 0.38, >= 22 => -0.2, >= 16.5 => -0.41, >= 15.5 => -0.31, >= 14.5 => -0.23, >= 13.5 => -0.15, >= 12.5 => -0.08, _ => 0 };
  }

  static TextTheme _tracked(TextTheme t) {
    TextStyle? fit(TextStyle? s) => s?.copyWith(letterSpacing: tracking(s.fontSize ?? 14));
    return t.copyWith(
      displayLarge: fit(t.displayLarge), displayMedium: fit(t.displayMedium), displaySmall: fit(t.displaySmall), //
      headlineLarge: fit(t.headlineLarge), headlineMedium: fit(t.headlineMedium), headlineSmall: fit(t.headlineSmall),
      titleLarge: fit(t.titleLarge), titleMedium: fit(t.titleMedium), titleSmall: fit(t.titleSmall),
      bodyLarge: fit(t.bodyLarge), bodyMedium: fit(t.bodyMedium), bodySmall: fit(t.bodySmall),
      labelLarge: fit(t.labelLarge), labelMedium: fit(t.labelMedium), labelSmall: fit(t.labelSmall),
    );
  }

  static ThemeData get light => forField(gloves: false);

  /// Icônes de la barre d'état : sombres sur fond clair, claires sur fond sombre.
  static SystemUiOverlayStyle get statusBar => SafeLensColors.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark;

  /// Thème de l'application, dans le mode de [SafeLensColors.dark]. [gloves] : mode terrain (gants) avec zones
  /// tactiles d'au moins 64 dp, champs plus hauts et bouton principal plus foncé (contraste AA du texte blanc).
  static ThemeData forField({required bool gloves}) {
    final dark = SafeLensColors.dark, ios = isIos;
    final ink = SafeLensColors.ink, muted = SafeLensColors.muted, line = SafeLensColors.line, card = SafeLensColors.card;
    final base = ThemeData(
      useMaterial3: true,
      brightness: dark ? Brightness.dark : Brightness.light,
      fontFamily: font,
      colorScheme: ColorScheme.fromSeed(
        seedColor: SafeLensColors.brandPetrol,
        brightness: dark ? Brightness.dark : Brightness.light,
        primary: ios ? SafeLensColors.accent : SafeLensColors.orange,
        secondary: SafeLensColors.petrol,
        surface: card,
        onSurface: ink,
        error: SafeLensColors.red,
      ),
      cupertinoOverrideTheme: CupertinoThemeData(
        brightness: dark ? Brightness.dark : Brightness.light,
        primaryColor: SafeLensColors.accent,
        scaffoldBackgroundColor: SafeLensColors.background,
      ),
      scaffoldBackgroundColor: SafeLensColors.background,
      visualDensity: gloves ? const VisualDensity(horizontal: 2, vertical: 2) : VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      splashFactory: ios ? NoSplash.splashFactory : null,
    );
    final buttonColor = ios ? SafeLensColors.action : gloves ? SafeLensColors.readable(SafeLensColors.orange, on: Colors.white) : SafeLensColors.orange;
    final colored = base.textTheme.apply(bodyColor: ink, displayColor: ink);
    final text = ios ? _tracked(colored) : colored;
    final fill = ios ? SafeLensColors.field : card;
    // iPhone : champ gris sans contour ; ailleurs, contour fin.
    InputBorder border(Color c, [double w = 1.5]) => fieldBorder(c, w);
    final idle = border(ios ? Colors.transparent : line);
    return base.copyWith(
      textTheme: text,
      dividerColor: line,
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: SafeLensPageTransitions(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.windows: SafeLensPageTransitions(),
      }),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: ink,
        iconTheme: ios ? IconThemeData(color: SafeLensColors.accent) : null,
        systemOverlayStyle: statusBar,
        elevation: 0,
        centerTitle: ios,
        titleTextStyle: TextStyle(fontFamily: font, fontSize: ios ? 17 : 18, fontWeight: ios ? FontWeight.w600 : FontWeight.w700, color: ink),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: buttonColor,
          foregroundColor: Colors.white,
          minimumSize: Size.fromHeight(gloves ? 64 : ios ? 52 : 56),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(SafeLensRadius.button)),
          textStyle: TextStyle(fontFamily: font, fontSize: ios ? 17 : 16, fontWeight: ios ? FontWeight.w600 : FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: ios ? SafeLensColors.accent : SafeLensColors.petrol,
          minimumSize: Size(gloves ? 64 : 48, gloves ? 56 : 44),
          textStyle: TextStyle(fontFamily: font, fontSize: ios ? 16 : null, fontWeight: ios ? FontWeight.w500 : FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ios ? SafeLensColors.accent : null,
          backgroundColor: ios ? SafeLensColors.field : null,
          minimumSize: ios ? Size(64, gloves ? 60 : 48) : null,
          side: ios ? BorderSide.none : BorderSide(color: line),
          textStyle: ios ? TextStyle(fontFamily: font, fontSize: 16.5, fontWeight: FontWeight.w600) : null,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(SafeLensRadius.button)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: fill,
        contentPadding: ios ? EdgeInsets.fromLTRB(16, gloves ? 14 : 9, 16, gloves ? 14 : 9) : EdgeInsets.symmetric(horizontal: 16, vertical: gloves ? 22 : 16),
        labelStyle: TextStyle(color: muted, fontWeight: FontWeight.w500),
        floatingLabelStyle: TextStyle(color: ios ? SafeLensColors.accent : SafeLensColors.petrol, fontWeight: FontWeight.w600),
        hintStyle: TextStyle(color: SafeLensColors.hint),
        prefixIconColor: muted,
        suffixIconColor: muted,
        border: idle,
        enabledBorder: idle,
        focusedBorder: border(ios ? SafeLensColors.accent : SafeLensColors.orange, ios ? 1.5 : 2),
        errorBorder: border(SafeLensColors.red),
        focusedErrorBorder: border(SafeLensColors.red, 2),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? SafeLensColors.softPetrol : card),
          foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? SafeLensColors.petrol : muted),
          side: WidgetStatePropertyAll(BorderSide(color: line, width: 1.2)),
          textStyle: WidgetStatePropertyAll(TextStyle(fontFamily: font, fontWeight: FontWeight.w600, fontSize: 13)),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
        ),
      ),
      switchTheme: ios
          ? SwitchThemeData(trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? CupertinoColors.systemGreen : null))
          : null,
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: Size.square(gloves ? 56 : ios ? 44 : 48), foregroundColor: ios ? SafeLensColors.accent : null),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: ios && dark ? SafeLensColors.raised : card,
        selectedColor: SafeLensColors.softOrange,
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        labelStyle: TextStyle(fontFamily: font, fontWeight: FontWeight.w600, fontSize: 12.5, color: ink),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: ios ? SafeLensColors.action : SafeLensColors.brandPetrol,
        foregroundColor: Colors.white,
        elevation: ios ? 2 : null,
        shape: const StadiumBorder(),
        extendedTextStyle: TextStyle(fontFamily: font, fontWeight: ios ? FontWeight.w600 : FontWeight.w700, fontSize: ios ? 16 : 15),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? const Color(0xFF3A3A3F) : (ios ? const Color(0xF2222226) : SafeLensColors.night),
        contentTextStyle: TextStyle(fontFamily: font, color: Colors.white, fontWeight: FontWeight.w500),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ios ? 24 : 16)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: SafeLensColors.sheet,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      dialogTheme: DialogThemeData(backgroundColor: card, surfaceTintColor: Colors.transparent),
      popupMenuTheme: PopupMenuThemeData(
        color: card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: TextStyle(fontFamily: font, color: ink, fontSize: 16),
      ),
    );
  }
}
