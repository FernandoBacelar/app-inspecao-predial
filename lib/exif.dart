import 'dart:io';
import 'dart:typed_data';

/// Data em que a foto foi batida, lida do EXIF do JPEG (DateTimeOriginal;
/// se faltar, DateTime). Retorna null se o arquivo não tiver essa informação.
Future<DateTime?> dataDaFoto(String caminho) async {
  try {
    final raf = await File(caminho).open();
    try {
      // o EXIF fica no começo do arquivo
      final bytes = await raf.read(256 * 1024);
      return dataExif(bytes);
    } finally {
      await raf.close();
    }
  } catch (_) {
    return null;
  }
}

DateTime? dataExif(Uint8List b) {
  if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8) return null;
  var i = 2;
  while (i + 4 <= b.length) {
    if (b[i] != 0xFF) return null;
    final marca = b[i + 1];
    if (marca == 0xD9 || marca == 0xDA) return null; // fim / início da imagem
    final tam = (b[i + 2] << 8) | b[i + 3];
    final ini = i + 4;
    if (marca == 0xE1 && ini + 6 <= b.length &&
        b[ini] == 0x45 && b[ini + 1] == 0x78 && b[ini + 2] == 0x69 && b[ini + 3] == 0x66) {
      return _tiff(b, ini + 6, (ini + tam - 2).clamp(0, b.length));
    }
    i = ini + tam - 2;
  }
  return null;
}

DateTime? _tiff(Uint8List b, int t, int fim) {
  if (t + 8 > fim) return null;
  final le = b[t] == 0x49; // "II" = little endian
  int u16(int o) => le ? b[o] | (b[o + 1] << 8) : (b[o] << 8) | b[o + 1];
  int u32(int o) => le
      ? b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24)
      : (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];

  /// Lê as entradas de um IFD: tag -> posição do valor/ponteiro.
  Map<int, int> ifd(int rel) {
    final r = <int, int>{};
    final o = t + rel;
    if (o + 2 > fim) return r;
    final n = u16(o);
    for (var k = 0; k < n; k++) {
      final e = o + 2 + k * 12;
      if (e + 12 > fim) break;
      r[u16(e)] = e;
    }
    return r;
  }

  DateTime? texto(int e) {
    final qtd = u32(e + 4);
    if (qtd < 19) return null;
    final o = t + u32(e + 8);
    if (o + 19 > fim) return null;
    final s = String.fromCharCodes(b.sublist(o, o + 19)); // "AAAA:MM:DD HH:MM:SS"
    final m = RegExp(r'^(\d{4}):(\d{2}):(\d{2}) (\d{2}):(\d{2}):(\d{2})$').firstMatch(s);
    if (m == null) return null;
    final v = [for (var g = 1; g <= 6; g++) int.parse(m.group(g)!)];
    if (v[0] < 1990 || v[1] < 1 || v[1] > 12 || v[2] < 1 || v[2] > 31) return null;
    return DateTime(v[0], v[1], v[2], v[3], v[4], v[5]);
  }

  final ifd0 = ifd(u32(t + 4));
  final ptrExif = ifd0[0x8769];
  if (ptrExif != null) {
    final ex = ifd(u32(ptrExif + 8));
    for (final tag in const [0x9003, 0x9004]) {
      final e = ex[tag];
      if (e != null) {
        final d = texto(e);
        if (d != null) return d;
      }
    }
  }
  final e = ifd0[0x0132];
  return e == null ? null : texto(e);
}
