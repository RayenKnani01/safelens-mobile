import 'dart:io';

/// Type réel d'une image, lu dans ses premiers octets : l'extension peut mentir.
String imageType(String path) {
  try {
    final f = File(path).openSync();
    final b = f.readSync(12);
    f.closeSync();
    if (b.length >= 4 && b[0] == 0x89 && b[1] == 0x50) return 'image/png';
    if (b.length >= 12 && String.fromCharCodes(b.sublist(8, 12)) == 'WEBP') return 'image/webp';
  } catch (_) {}
  return 'image/jpeg';
}
