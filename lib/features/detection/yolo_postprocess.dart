import 'dart:math' as math;
import 'dart:typed_data';

/// Une détection du modèle, en coordonnées normalisées (0–1) de l'image d'origine.
class Detection {
  const Detection(this.label, this.confidence, this.left, this.top, this.width, this.height);

  final String label;
  final double confidence;
  final double left, top, width, height;

  /// Surface commune aux deux boîtes.
  double overlap(Detection o) {
    final x1 = math.max(left, o.left), y1 = math.max(top, o.top);
    final x2 = math.min(left + width, o.left + o.width), y2 = math.min(top + height, o.top + o.height);
    return math.max(0.0, x2 - x1) * math.max(0.0, y2 - y1);
  }

  double iou(Detection o) {
    final inter = overlap(o);
    final union = width * height + o.width * o.height - inter;
    return union <= 0 ? 0 : inter / union;
  }

  @override
  String toString() => '$label ${(confidence * 100).round()}%';
}

/// Mise à l'échelle « letterbox » : l'image est réduite sans déformation puis centrée dans un carré [size].
class Letterbox {
  Letterbox(this.srcW, this.srcH, this.size)
      : scale = size / math.max(srcW, srcH),
        padX = (size - srcW * (size / math.max(srcW, srcH))) / 2,
        padY = (size - srcH * (size / math.max(srcW, srcH))) / 2;

  final int srcW, srcH, size;
  final double scale, padX, padY;
}

/// Confiance minimale de chaque classe. Une fuite prend toutes les formes, donc le modèle en est moins sûr :
/// son seuil est plus bas. Il a été choisi sur des photos de validation (ai/eval/class_threshold.py), pas au jugé.
const sureFrom = 0.35;
const classConfidence = {'spill': 0.15};

/// Décode la sortie YOLO11 [1, 4 + classes, n] (cx, cy, w, h en pixels du carré d'entrée, puis un score par classe),
/// filtre par confiance et applique la suppression des non-maxima par classe.
List<Detection> decodeYolo(
  Float32List out,
  int anchors,
  List<String> labels,
  Letterbox lb, {
  double minConfidence = sureFrom,
  Map<String, double> perClass = classConfidence,
  double iouThreshold = 0.5,
  int maxResults = 30,
}) {
  final nc = labels.length;
  final candidates = <Detection>[];
  for (var a = 0; a < anchors; a++) {
    var best = 0.0, cls = -1;
    for (var c = 0; c < nc; c++) {
      final s = out[(4 + c) * anchors + a];
      if (s > best) {
        best = s;
        cls = c;
      }
    }
    if (cls < 0 || best < (perClass[labels[cls]] ?? minConfidence)) continue;
    final cx = out[a], cy = out[anchors + a], w = out[2 * anchors + a], h = out[3 * anchors + a];
    // Retour aux coordonnées de l'image d'origine, normalisées.
    final x0 = ((cx - w / 2) - lb.padX) / lb.scale / lb.srcW;
    final y0 = ((cy - h / 2) - lb.padY) / lb.scale / lb.srcH;
    final nw = w / lb.scale / lb.srcW, nh = h / lb.scale / lb.srcH;
    final left = x0.clamp(0.0, 1.0), top = y0.clamp(0.0, 1.0);
    candidates.add(Detection(labels[cls], best, left, top,
        (x0 + nw).clamp(0.0, 1.0) - left, (y0 + nh).clamp(0.0, 1.0) - top));
  }
  candidates.sort((a, b) => b.confidence.compareTo(a.confidence));
  final kept = <Detection>[];
  for (final d in candidates) {
    if (kept.any((k) => k.label == d.label && k.iou(d) > iouThreshold)) continue;
    kept.add(d);
    if (kept.length >= maxResults) break;
  }
  return oneBoxPerLeak(kept);
}

/// Une flaque n'a pas de bord net : le modèle en encadre souvent un morceau en plus du tout.
/// On garde la grande boîte, avec la meilleure des deux confiances.
List<Detection> oneBoxPerLeak(List<Detection> found) {
  final leaks = <Detection>[];
  final bySize = found.where((d) => d.label == 'spill').toList()..sort((a, b) => (b.width * b.height).compareTo(a.width * a.height));
  for (final d in bySize) {
    final whole = leaks.indexWhere((k) => k.overlap(d) >= 0.8 * d.width * d.height);
    if (whole < 0) {
      leaks.add(d);
    } else {
      final k = leaks[whole];
      leaks[whole] = Detection(k.label, math.max(k.confidence, d.confidence), k.left, k.top, k.width, k.height);
    }
  }
  return [...found.where((d) => d.label != 'spill'), ...leaks];
}
