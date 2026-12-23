import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'motion.dart';

/// Palette SafeLens (maquette Figma « SafeLens — Mobile redesign »).
class SafeLensColors {
  // Marque
  static const orange = Color(0xFFFF6A2B);
  static const pink = Color(0xFFFF3D7F);
  static const violet = Color(0xFF6D4AFF);
  static const teal = Color(0xFF12C8A2);
  static const amber = Color(0xFFFFB020);
  static const red = Color(0xFFFF4D5E);
  static const sky = Color(0xFF2BA8FF);

  // Texte et surfaces
  static const ink = Color(0xFF0E1636);
  static const muted = Color(0xFF5B6488);
  static const background = Color(0xFFF4F6FF);
  static const card = Colors.white;
  static const line = Color(0xFFE6E9F5);

  // Fonds doux
  static const softViolet = Color(0xFFEEEAFF);
  static const softOrange = Color(0xFFFFF0E8);
  static const softTeal = Color(0xFFE2FAF4);
  static const softRed = Color(0xFFFFE8EB);
  static const softAmber = Color(0xFFFFF5DC);
  static const softSky = Color(0xFFE4F4FF);

  // Anciens noms, gardés pour le code existant
  static const navy = ink;
  static const critical = red;
  static const warning = amber;
  static const success = teal;

  /// Version assez foncée de [c] pour du texte lisible sur fond clair (contraste WCAG AA ≥ 4,5:1).
  static Color readable(Color c, {Color on = Colors.white}) {
    double ratio(Color x) {
      final a = x.computeLuminance(), b = on.computeLuminance();
      return (a > b ? a + 0.05 : b + 0.05) / (a > b ? b + 0.05 : a + 0.05);
    }

    var hsl = HSLColor.fromColor(c);
    while (ratio(hsl.toColor()) < 4.5 && hsl.lightness > 0.05) {
      hsl = hsl.withLightness(hsl.lightness - 0.03);
    }
    return hsl.toColor();
  }
}

class SafeLensGradients {
  /// Bouton principal, bouton « + ».
  static const brand = LinearGradient(colors: [SafeLensColors.orange, SafeLensColors.pink]);

  /// En-têtes d'écran.
  static const hero = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [SafeLensColors.orange, SafeLensColors.pink, SafeLensColors.violet],
    stops: [0, 0.55, 1],
  );

  /// Voile posé sur les photos : sombre du côté du texte, couleurs de la marque à l'opposé.
  static const photo = LinearGradient(
    begin: AlignmentDirectional.topStart,
    end: AlignmentDirectional.bottomEnd,
    colors: [Color(0xD90E1636), Color(0x992A1A6B), Color(0x80C22A6A), Color(0x66FF6A2B)],
    stops: [0, 0.42, 0.8, 1],
  );

  /// Variante violette (actions, inspections).
  static const photoViolet = LinearGradient(
    begin: AlignmentDirectional.topStart,
    end: AlignmentDirectional.bottomEnd,
    colors: [Color(0xD90E1636), Color(0xA63B1FA8), Color(0x806D4AFF)],
  );

  /// Photo plein écran avec le texte en bas.
  static const photoTall = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x800E1636), Color(0x140E1636), Color(0xB30E1636), Color(0xF20E1636)],
    stops: [0, 0.3, 0.62, 1],
  );

  /// Tout ce qui vient de l'IA.
  static const ai = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [SafeLensColors.violet, Color(0xFF8F55FF), SafeLensColors.pink],
  );
}

class SafeLensShadows {
  static List<BoxShadow> card = [
    BoxShadow(color: SafeLensColors.ink.withValues(alpha: 0.07), blurRadius: 24, offset: const Offset(0, 8)),
  ];

  static List<BoxShadow> glow(Color c) => [
        BoxShadow(color: c.withValues(alpha: 0.38), blurRadius: 28, spreadRadius: -4, offset: const Offset(0, 12)),
      ];
}

class SafeLensTheme {
  static const font = 'PlusJakartaSans';

  static ThemeData get light => forField(gloves: false);

  /// Thème de l'application. [gloves] : mode terrain (gants) avec zones tactiles d'au moins 64 dp,
  /// champs plus hauts et bouton principal plus foncé (contraste AA du texte blanc).
  static ThemeData forField({required bool gloves}) {
    final base = ThemeData(
      useMaterial3: true,
      fontFamily: font,
      colorScheme: ColorScheme.fromSeed(
        seedColor: SafeLensColors.violet,
        primary: SafeLensColors.orange,
        secondary: SafeLensColors.violet,
        surface: SafeLensColors.card,
        error: SafeLensColors.red,
      ),
      scaffoldBackgroundColor: SafeLensColors.background,
      visualDensity: gloves ? const VisualDensity(horizontal: 2, vertical: 2) : VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
    );
    final buttonColor = gloves ? SafeLensColors.readable(SafeLensColors.orange) : SafeLensColors.orange;
    final text = base.textTheme.apply(bodyColor: SafeLensColors.ink, displayColor: SafeLensColors.ink);
    OutlineInputBorder border(Color c, [double w = 1.5]) =>
        OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: c, width: w));
    return base.copyWith(
      textTheme: text,
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: SafeLensPageTransitions(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.windows: SafeLensPageTransitions(),
      }),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: SafeLensColors.ink,
        systemOverlayStyle: SystemUiOverlayStyle.dark, // fond clair : icônes d'état sombres
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(fontFamily: font, fontSize: 18, fontWeight: FontWeight.w700, color: SafeLensColors.ink),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: buttonColor,
          minimumSize: Size.fromHeight(gloves ? 64 : 56),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          textStyle: const TextStyle(fontFamily: font, fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: SafeLensColors.violet,
          minimumSize: Size(gloves ? 64 : 48, gloves ? 56 : 44),
          textStyle: const TextStyle(fontFamily: font, fontWeight: FontWeight.w700),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: gloves ? 22 : 16),
        labelStyle: const TextStyle(color: SafeLensColors.muted, fontWeight: FontWeight.w500),
        floatingLabelStyle: const TextStyle(color: SafeLensColors.violet, fontWeight: FontWeight.w600),
        hintStyle: const TextStyle(color: Color(0xFF9AA1BE)),
        prefixIconColor: SafeLensColors.muted,
        border: border(SafeLensColors.line),
        enabledBorder: border(SafeLensColors.line),
        focusedBorder: border(SafeLensColors.orange, 2),
        errorBorder: border(SafeLensColors.red),
        focusedErrorBorder: border(SafeLensColors.red, 2),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.selected) ? SafeLensColors.softViolet : Colors.white),
          foregroundColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.selected) ? SafeLensColors.violet : SafeLensColors.muted),
          side: const WidgetStatePropertyAll(BorderSide(color: SafeLensColors.line, width: 1.2)),
          textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: font, fontWeight: FontWeight.w600, fontSize: 13)),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: Size.square(gloves ? 56 : 48)),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: Colors.white,
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        labelStyle: const TextStyle(fontFamily: font, fontWeight: FontWeight.w600, fontSize: 12.5, color: SafeLensColors.ink),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: SafeLensColors.violet,
        foregroundColor: Colors.white,
        shape: StadiumBorder(),
        extendedTextStyle: TextStyle(fontFamily: font, fontWeight: FontWeight.w700, fontSize: 15),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: SafeLensColors.ink,
        contentTextStyle: const TextStyle(fontFamily: font, color: Colors.white, fontWeight: FontWeight.w500),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }
}
