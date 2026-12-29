import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import 'adaptive.dart';
import 'forms.dart';
import 'i18n.dart';
import 'icons.dart';
import 'theme.dart';
import 'ui.dart';

/// Côté de la photo gardée : nette sur tous les écrans, et légère.
const photoSide = 512;

/// Cadre une image dans un cercle : on la déplace, on pince, ou on se sert du curseur (avec des gants).
/// [onSave] reçoit un JPEG carré, redessiné : ni position GPS, ni date, ni modèle du téléphone.
class CropScreen extends StatefulWidget {
  const CropScreen({super.key, required this.data, required this.onSave});

  final Uint8List data;

  /// La page se ferme quand il a réussi ; sinon elle reste, avec la raison.
  final Future<void> Function(Uint8List jpeg) onSave;

  @override
  State<CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends State<CropScreen> with FormRunner {
  static const _max = 4.0;
  final _view = TransformationController();
  ui.Image? _image;
  double _side = 0;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    _view.dispose();
    _image?.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.data); // tourne l'image comme elle a été prise
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (!mounted) return frame.image.dispose();
      setState(() => _image = frame.image);
    } catch (_) {
      if (mounted) setState(() => error = tr('Cette image ne s’ouvre pas. Choisissez-en une autre.'));
    }
  }

  /// Taille de l'image à l'écran sans zoom : son petit côté remplit le cadre.
  Size _fit(ui.Image i) {
    final k = _side / math.min(i.width, i.height);
    return Size(i.width * k, i.height * k);
  }

  double get _scale => _view.value.getMaxScaleOnAxis();
  Offset get _shift => Offset(_view.value.storage[12], _view.value.storage[13]);

  /// Place l'image, sans jamais laisser de vide dans le cadre.
  void _place(ui.Image i, double scale, Offset shift) {
    final s = _fit(i) * scale;
    final x = shift.dx.clamp(math.min<double>(0, _side - s.width), 0.0), y = shift.dy.clamp(math.min<double>(0, _side - s.height), 0.0);
    _view.value = Matrix4.identity()
      ..translateByDouble(x, y, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  /// Le curseur zoome vers le centre du cadre.
  void _zoom(double scale) {
    final c = Offset(_side / 2, _side / 2);
    _place(_image!, scale, c - (c - _shift) * (scale / _scale));
  }

  /// Nouvelle taille d'écran : on repart du centre.
  void _resize(double side) {
    if (side == _side || _image == null) return;
    _side = side;
    final s = _fit(_image!);
    _place(_image!, 1, Offset((side - s.width) / 2, (side - s.height) / 2));
  }

  Future<Uint8List> _render() async {
    final i = _image!;
    final px = i.width / _fit(i).width / _scale; // pixels de l'image par point du cadre
    final from = Rect.fromLTWH(-_shift.dx * px, -_shift.dy * px, _side * px, _side * px);
    const to = Rect.fromLTWH(0, 0, photoSide * 1.0, photoSide * 1.0);
    final recorder = ui.PictureRecorder();
    Canvas(recorder, to)
      ..drawRect(to, Paint()..color = Colors.white) // image transparente
      ..drawImageRect(i, from, to, Paint()..filterQuality = FilterQuality.high);
    final picture = recorder.endRecording();
    final out = await picture.toImage(photoSide, photoSide);
    picture.dispose();
    final raw = await out.toByteData(format: ui.ImageByteFormat.rawRgba);
    out.dispose();
    final pixels = img.Image.fromBytes(width: photoSide, height: photoSide, bytes: raw!.buffer, numChannels: 4);
    return img.encodeJpg(pixels.convert(numChannels: 3), quality: 88);
  }

  Future<void> _save() async {
    if (await run(() async => widget.onSave(await _render())) && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final i = _image;
    return Scaffold(
      appBar: TopBar(title: tr('Photo de profil')),
      body: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: i == null
              ? Center(child: error == null ? const Spinner(size: 32) : EmptyState(icon: Icons.image_not_supported_outlined, text: error!))
              : LayoutBuilder(builder: (context, c) {
                  _resize(math.min(c.maxWidth, c.maxHeight * 0.62).floorToDouble());
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Center(child: SizedBox.square(dimension: _side, child: _frame(i))),
                    // Écran bas ou grand texte : les commandes défilent, la photo garde sa taille.
                    Expanded(child: Align(alignment: Alignment.bottomCenter, child: SingleChildScrollView(child: _controls()))),
                  ]);
                }),
        ),
      ),
    );
  }

  Widget _frame(ui.Image i) => Stack(children: [
        Positioned.fill(
          child: Semantics(
            image: true,
            label: tr('Photo à cadrer'),
            child: AbsorbPointer(
              absorbing: busy,
              child: InteractiveViewer(
                key: const Key('crop'),
                transformationController: _view,
                constrained: false,
                minScale: 1,
                maxScale: _max,
                child: SizedBox.fromSize(size: _fit(i), child: RawImage(image: i, fit: BoxFit.fill, filterQuality: FilterQuality.medium)),
              ),
            ),
          ),
        ),
        Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _Hole(SafeLensColors.background, SafeLensColors.petrol)))),
      ]);

  Widget _controls() => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 14),
        Text(tr('Déplacez la photo, pincez pour zoomer.'), textAlign: TextAlign.center, style: TextStyle(color: SafeLensColors.muted, fontSize: 15)),
        const SizedBox(height: 6),
        Row(children: [
          AppIcon(Icons.remove_rounded, size: 18, color: SafeLensColors.muted),
          Expanded(
            child: ValueListenableBuilder(
              valueListenable: _view,
              builder: (_, __, ___) => Slider.adaptive(
                key: const Key('crop-zoom'),
                min: 1,
                max: _max,
                value: _scale.clamp(1, _max),
                activeColor: SafeLensColors.action,
                semanticFormatterCallback: (v) => '${tr('Zoom')} ${(v * 100).round()} %',
                onChanged: busy ? null : _zoom,
              ),
            ),
          ),
          AppIcon(Icons.add_rounded, size: 18, color: SafeLensColors.muted),
        ]),
        FormError(error),
        const SizedBox(height: 14),
        GradientButton(key: const Key('crop-save'), label: tr('Utiliser cette photo'), icon: Icons.check_rounded, busy: busy, onPressed: _save),
      ]);
}

/// Voile autour du cercle gardé.
class _Hole extends CustomPainter {
  _Hole(this.veil, this.ring);

  final Color veil, ring;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    canvas
      ..drawPath(
          Path()
            ..fillType = PathFillType.evenOdd
            ..addRect(all.inflate(1))
            ..addOval(all.deflate(2)),
          Paint()..color = veil.withValues(alpha: 0.78))
      ..drawOval(
          all.deflate(2),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..color = ring);
  }

  @override
  bool shouldRepaint(_Hole old) => old.veil != veil || old.ring != ring;
}
