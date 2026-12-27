import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safelens_mobile/core/i18n.dart';
import 'package:safelens_mobile/core/theme.dart';
import 'package:safelens_mobile/features/detection/suggestions.dart';
import 'package:safelens_mobile/features/detection/yolo_postprocess.dart';
import 'package:safelens_mobile/features/incidents/incident.dart';
import 'package:safelens_mobile/features/settings/settings_cards.dart';

void main() {
  tearDown(() => AppSettings.instance.reset());

  group('YOLO post-processing', () {
    const labels = ['person', 'helmet', 'no_helmet'];
    const n = 4; // 4 ancres

    Float32List output(List<List<double>> boxes) {
      // boxes : [cx, cy, w, h, s_person, s_helmet, s_no_helmet] par ancre → tenseur [4 + 3, n]
      final out = Float32List((4 + labels.length) * n);
      for (var a = 0; a < boxes.length; a++) {
        for (var r = 0; r < 7; r++) {
          out[r * n + a] = boxes[a][r];
        }
      }
      return out;
    }

    test('keeps confident boxes, merges overlapping ones and maps back to the original photo', () {
      final out = output([
        [320, 320, 100, 200, 0.9, 0, 0], // personne au centre
        [322, 318, 104, 198, 0.8, 0, 0], // doublon de la même personne
        [100, 160, 40, 40, 0, 0, 0.7], // sans casque
        [500, 500, 50, 50, 0.1, 0, 0], // trop faible
      ]);
      // Photo 1280 × 640 : réduite à 640 × 320, bandes de 160 px en haut et en bas.
      final lb = Letterbox(1280, 640, 640);
      final d = decodeYolo(out, n, labels, lb);
      expect(d.map((x) => x.label), ['person', 'no_helmet']);
      expect(d.first.confidence, closeTo(0.9, 1e-6));
      // centre (320, 320) dans le carré → (640, 320) dans la photo → 0,5 / 0,5 normalisé
      expect(d.first.left + d.first.width / 2, closeTo(0.5, 1e-3));
      expect(d.first.top + d.first.height / 2, closeTo(0.5, 1e-3));
      expect(d.first.height, closeTo(200 / 320, 1e-3));
    });

    test('accepts a less certain leak, but not a less certain person', () {
      const names = ['person', 'spill', 'fire'];
      final out = output([
        [320, 320, 100, 200, 0.2, 0, 0], // personne incertaine : ignorée
        [100, 500, 80, 40, 0, 0.2, 0], // fuite incertaine : gardée
        [500, 500, 80, 40, 0, 0.1, 0], // sous le seuil des fuites
      ]);
      expect(decodeYolo(out, n, names, Letterbox(640, 640, 640)).map((x) => x.label), ['spill']);
    });

    test('a piece of a puddle is not a second leak', () {
      final d = oneBoxPerLeak(const [
        Detection('spill', 0.37, 0.8, 0.6, 0.18, 0.2),
        Detection('person', 0.9, 0.3, 0.6, 0.1, 0.3),
        Detection('spill', 0.29, 0.2, 0.5, 0.8, 0.5),
        Detection('spill', 0.2, 0, 0, 0.1, 0.1),
      ]);
      expect(d.map((x) => (x.label, x.confidence, x.left)), [('person', 0.9, 0.3), ('spill', 0.37, 0.2), ('spill', 0.2, 0.0)]);
    });

    test('an uncertain leak never hides a certain hazard', () {
      const maybeLeak = Detection('spill', 0.2, 0, 0, 0.1, 0.1), leak = Detection('spill', 0.5, 0, 0, 0.1, 0.1);
      const bareHead = Detection('no_helmet', 0.8, 0, 0, 0.1, 0.1), person = Detection('person', 0.8, 0, 0, 0.1, 0.1);
      expect(guessFromDetections(labelsSeen([maybeLeak, person]))!.type, IncidentType.spill);
      expect(guessFromDetections(labelsSeen([maybeLeak, bareHead]))!.type, IncidentType.ppe);
      expect(guessFromDetections(labelsSeen([leak, bareHead]))!.type, IncidentType.spill);
    });

    test('suggests the incident type from what the phone saw', () {
      expect(guessFromDetections({'person', 'no_helmet'})!.type, IncidentType.ppe);
      expect(guessFromDetections({'fire', 'no_helmet'})!.severity, Severity.high);
      expect(guessFromDetections({'person', 'helmet', 'vest'}), isNull);
      expect(isHazard('no_vest'), isTrue);
      expect(isHazard('helmet'), isFalse);
    });

    test('describes the hazards seen, counted, and nothing when there are none', () {
      const d = [
        Detection('no_helmet', 0.8, 0, 0, 0.1, 0.1),
        Detection('no_helmet', 0.7, 0.5, 0, 0.1, 0.1),
        Detection('helmet', 0.9, 0.2, 0, 0.1, 0.1),
        Detection('fire', 0.6, 0.3, 0.3, 0.2, 0.2),
      ];
      expect(describeDetections(d), contains('sans casque (2), flammes (1)'));
      expect(describeDetections(const [Detection('helmet', 0.9, 0, 0, 0.1, 0.1)]), '');
    });
  });

  group('Languages', () {
    test('translates with arguments and falls back to French', () async {
      expect(tr('Nouveau signalement'), 'Nouveau signalement');
      await AppSettings.instance.setLang(AppLang.en);
      expect(tr('Nouveau signalement'), 'New report');
      expect(tr('{0} au total', [12]), '12 in total');
      expect(tr('Texte sans traduction'), 'Texte sans traduction');
      await AppSettings.instance.setLang(AppLang.ar);
      expect(tr('Se connecter'), 'تسجيل الدخول');
      expect(AppLang.ar.rtl, isTrue);
    });

    testWidgets('the profile switches the language and the gloves mode', (t) async {
      await t.pumpWidget(MaterialApp(theme: SafeLensTheme.light, home: const Scaffold(body: SingleChildScrollView(child: SettingsCards()))));
      expect(find.text('Langue de l’application'), findsOneWidget);
      await t.tap(find.text('English'));
      await t.pump();
      expect(AppSettings.instance.lang, AppLang.en);
      expect(find.text('App language'), findsOneWidget);
      await t.tap(find.byKey(const Key('gloves-mode')));
      await t.pump();
      expect(AppSettings.instance.gloves, isTrue);
    });
  });

  test('gloves mode makes buttons bigger and text readable', () {
    final normal = SafeLensTheme.forField(gloves: false);
    final gloves = SafeLensTheme.forField(gloves: true);
    Size min(ThemeData th) => th.filledButtonTheme.style!.minimumSize!.resolve({})!;
    expect(min(gloves).height, greaterThan(min(normal).height));
    // Texte coloré lisible : contraste ≥ 4,5:1 sur fond blanc.
    final c = SafeLensColors.readable(SafeLensColors.teal);
    final ratio = (1.05) / (c.computeLuminance() + 0.05);
    expect(ratio, greaterThanOrEqualTo(4.5));
  });
}
