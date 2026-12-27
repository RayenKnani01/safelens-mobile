import 'dart:typed_data';

/// Son d'un fichier WAV (PCM 16 bits), en mono, valeurs de -1 à 1.
/// L'iPhone ajoute des blocs de remplissage avant le son : on les saute au lieu de compter 44 octets.
({Float32List samples, int rate})? readWav(Uint8List bytes) {
  if (bytes.length < 44) return null;
  final d = ByteData.sublistView(bytes);
  String tag(int at) => String.fromCharCodes(bytes, at, at + 4);
  if (tag(0) != 'RIFF' || tag(8) != 'WAVE') return null;
  var at = 12, channels = 0, rate = 0, bits = 0;
  while (at + 8 <= bytes.length) {
    final id = tag(at), size = d.getUint32(at + 4, Endian.little), body = at + 8;
    if (id == 'fmt ' && body + 16 <= bytes.length) {
      channels = d.getUint16(body + 2, Endian.little);
      rate = d.getUint32(body + 4, Endian.little);
      bits = d.getUint16(body + 14, Endian.little);
    } else if (id == 'data') {
      if (bits != 16 || channels < 1 || rate == 0) return null;
      // Un enregistrement coupé peut annoncer une taille nulle ou trop grande.
      final end = size == 0 || body + size > bytes.length ? bytes.length : body + size;
      final n = (end - body) ~/ (2 * channels);
      final out = Float32List(n);
      for (var i = 0; i < n; i++) {
        var sum = 0;
        for (var c = 0; c < channels; c++) {
          sum += d.getInt16(body + 2 * (i * channels + c), Endian.little);
        }
        out[i] = sum / (channels * 32768);
      }
      return (samples: out, rate: rate);
    }
    at = body + size + (size & 1);
  }
  return null;
}

/// Coupe une longue note en morceaux de [seconds] au plus, à l'endroit le plus calme, jamais au milieu d'un mot.
List<Float32List> splitAtPauses(Float32List samples, int rate, {int seconds = 20}) {
  final max = rate * seconds, frame = rate ~/ 10;
  final out = <Float32List>[];
  var start = 0;
  while (samples.length - start > max) {
    var best = start + max, quietest = double.infinity;
    for (var f = start + max - rate * 6; f + frame <= start + max; f += frame ~/ 2) {
      var e = 0.0;
      for (var i = f; i < f + frame; i++) {
        e += samples[i] * samples[i];
      }
      if (e < quietest) {
        quietest = e;
        best = f + frame ~/ 2;
      }
    }
    out.add(Float32List.sublistView(samples, start, best));
    start = best;
  }
  out.add(Float32List.sublistView(samples, start));
  return out;
}
