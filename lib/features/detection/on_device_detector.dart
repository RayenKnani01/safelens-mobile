import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

import 'yolo_postprocess.dart';

export 'yolo_postprocess.dart' show Detection;

/// Détection des dangers sur le téléphone (YOLO11n en TFLite) : instantanée et sans réseau.
class OnDeviceDetector {
  OnDeviceDetector._(this._interpreter, this.labels, this.size);

  static const _model = 'assets/models/safelens_yolo11n_640.tflite';
  static const _labels = 'assets/models/safelens_yolo11n_640.labels.json';
  static Future<OnDeviceDetector?>? _instance;

  final IsolateInterpreter _interpreter;
  final List<String> labels;
  final int size;

  /// Charge le modèle une seule fois ; null si le téléphone ne peut pas l'exécuter.
  static Future<OnDeviceDetector?> load() async {
    final d = await (_instance ??= _load());
    if (d == null) _instance = null; // échec : on réessaiera à la prochaine photo
    return d;
  }

  static Future<OnDeviceDetector?> _load() async {
    try {
      final meta = jsonDecode(await rootBundle.loadString(_labels)) as Map<String, dynamic>;
      final interpreter = await Interpreter.fromAsset(_model, options: InterpreterOptions()..threads = 4);
      final isolate = await IsolateInterpreter.create(address: interpreter.address);
      return OnDeviceDetector._(isolate, (meta['labels'] as List).cast<String>(), (meta['imgsz'] as num).toInt());
    } catch (e) {
      debugPrint('Détection sur le téléphone indisponible : $e');
      return null;
    }
  }

  /// Dangers vus sur une photo (coordonnées normalisées) et taille de l'image.
  Future<DeviceResult> detect(String path) async {
    final prepared = await compute(_prepare, (path, size));
    if (prepared == null) return const DeviceResult(1, 1, []);
    final (input, w, h) = prepared;
    final anchors = (size ~/ 32) * (size ~/ 32) + (size ~/ 16) * (size ~/ 16) + (size ~/ 8) * (size ~/ 8);
    final output = List.generate(1, (_) => List.generate(4 + labels.length, (_) => List.filled(anchors, 0.0)));
    await _interpreter.run(input.reshape([1, size, size, 3]), output);
    final flat = Float32List(anchors * (4 + labels.length));
    for (var r = 0; r < 4 + labels.length; r++) {
      flat.setRange(r * anchors, (r + 1) * anchors, output[0][r]);
    }
    return DeviceResult(w, h, decodeYolo(flat, anchors, labels, Letterbox(w, h, size)));
  }
}

/// Résultat de la détection sur une photo.
class DeviceResult {
  const DeviceResult(this.width, this.height, this.detections);

  final int width, height;
  final List<Detection> detections;
}

/// Image → tenseur [size × size × 3] normalisé (letterbox, fond gris 114 comme à l'entraînement). Tourne dans un isolate.
(Float32List, int, int)? _prepare((String, int) args) {
  final (path, size) = args;
  final bytes = File(path).readAsBytesSync();
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  final src = img.bakeOrientation(decoded);
  final lb = Letterbox(src.width, src.height, size);
  final resized = img.copyResize(src,
      width: (src.width * lb.scale).round(), height: (src.height * lb.scale).round(), interpolation: img.Interpolation.linear);
  final canvas = img.Image(width: size, height: size)..clear(img.ColorRgb8(114, 114, 114));
  img.compositeImage(canvas, resized, dstX: lb.padX.round(), dstY: lb.padY.round());
  final input = Float32List(size * size * 3);
  var i = 0;
  for (final p in canvas) {
    input[i++] = p.r / 255.0;
    input[i++] = p.g / 255.0;
    input[i++] = p.b / 255.0;
  }
  return (input, src.width, src.height);
}
