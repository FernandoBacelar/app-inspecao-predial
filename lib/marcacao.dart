import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Marcações desenhadas sobre uma foto (seta, círculo, retângulo, à mão livre
/// e texto). Ficam guardadas à parte, em JSON, com coordenadas de 0 a 1 em
/// relação à foto: a foto original nunca é alterada.
///
/// Este arquivo é Dart puro (sem Flutter): também roda na montagem do PDF e
/// no preparo das fotos para a IA.
enum TipoMarca { seta, circulo, retangulo, livre, texto }

/// Cores disponíveis (ARGB).
const coresMarca = <String, int>{
  'vermelho': 0xFFE53935,
  'amarelo': 0xFFFFD600,
  'branco': 0xFFFFFFFF,
};

class Marca {
  final TipoMarca tipo;
  final String cor;
  /// Pontos x,y alternados (0..1). Seta/círculo/retângulo: início e fim;
  /// à mão livre: o traço todo; texto: o ponto de ancoragem.
  final List<double> pontos;
  final String texto;

  Marca(this.tipo, this.cor, this.pontos, {this.texto = ''});

  int get argb => coresMarca[cor] ?? coresMarca['vermelho']!;

  Map<String, Object?> toJson() => {
        't': tipo.name,
        'c': cor,
        'p': [for (final v in pontos) double.parse(v.toStringAsFixed(4))],
        if (texto.isNotEmpty) 's': texto,
      };

  static Marca? fromJson(Map<String, dynamic> j) {
    final tipo = TipoMarca.values.where((t) => t.name == j['t']).firstOrNull;
    final p = (j['p'] as List?)?.map((e) => (e as num).toDouble()).toList();
    if (tipo == null || p == null || p.length < 2) return null;
    return Marca(tipo, (j['c'] as String?) ?? 'vermelho', p, texto: (j['s'] as String?) ?? '');
  }
}

List<Marca> lerMarcas(String json) {
  if (json.trim().isEmpty) return [];
  try {
    return [
      for (final e in jsonDecode(json) as List)
        if (Marca.fromJson(e as Map<String, dynamic>) case final m?) m,
    ];
  } catch (_) {
    return [];
  }
}

String gravarMarcas(List<Marca> marcas) => marcas.isEmpty ? '' : jsonEncode([for (final m in marcas) m.toJson()]);

// ---------------------------------------------------------------- medidas comuns
// (as mesmas proporções na tela e na foto final, para ficar igual)

/// Espessura do traço em relação ao maior lado da foto.
double espessuraMarca(double w, double h) => math.max(w, h) * 0.0055;

/// Tamanho da ponta da seta em relação ao maior lado da foto.
double pontaSeta(double w, double h) => math.max(w, h) * 0.035;

/// Altura da letra do texto em relação ao maior lado da foto.
double alturaTextoMarca(double w, double h) => math.max(w, h) * 0.03;

/// As duas linhas da ponta da seta (de p1 para p2), em pixels.
List<(double, double, double, double)> linhasPontaSeta(double x1, double y1, double x2, double y2, double tam) {
  final ang = math.atan2(y2 - y1, x2 - x1);
  const abertura = 0.45; // ~26 graus
  return [
    for (final s in [-1, 1])
      (x2, y2, x2 - tam * math.cos(ang + s * abertura), y2 - tam * math.sin(ang + s * abertura)),
  ];
}

// ---------------------------------------------------------------- foto final (JPEG)

/// Bytes da foto para enviar à IA: com as marcações desenhadas, se houver.
Future<Uint8List> lerFotoComMarcas(String caminho, String marcacoes) async {
  final b = await File(caminho).readAsBytes();
  if (lerMarcas(marcacoes).isEmpty) return b;
  return Isolate.run(() => aplicarMarcacoes(b, marcacoes));
}


/// Devolve a foto com as marcações desenhadas por cima (JPEG), já virada na
/// orientação certa e reduzida para no máximo [maxLado] pixels.
/// Sem marcações, devolve os bytes originais.
Uint8List aplicarMarcacoes(Uint8List jpeg, String json, {int maxLado = 1600}) {
  final marcas = lerMarcas(json);
  if (marcas.isEmpty) return jpeg;
  var im = img.decodeImage(jpeg);
  if (im == null) return jpeg;
  im = img.bakeOrientation(im);
  if (math.max(im.width, im.height) > maxLado) {
    im = im.width >= im.height ? img.copyResize(im, width: maxLado) : img.copyResize(im, height: maxLado);
  }
  final foto = im;
  final w = foto.width.toDouble(), h = foto.height.toDouble();
  final esp = espessuraMarca(w, h);

  for (final m in marcas) {
    final c = img.ColorRgb8((m.argb >> 16) & 0xFF, (m.argb >> 8) & 0xFF, m.argb & 0xFF);
    final pts = [for (var i = 0; i + 1 < m.pontos.length; i += 2) (m.pontos[i] * w, m.pontos[i + 1] * h)];
    void linha(double ax, double ay, double bx, double by) => img.drawLine(foto,
        x1: ax.round(), y1: ay.round(), x2: bx.round(), y2: by.round(), color: c, thickness: esp, antialias: true);

    switch (m.tipo) {
      case TipoMarca.seta:
        if (pts.length < 2) break;
        final (x1, y1) = pts.first;
        final (x2, y2) = pts.last;
        linha(x1, y1, x2, y2);
        for (final (a, b, cx, cy) in linhasPontaSeta(x1, y1, x2, y2, pontaSeta(w, h))) {
          linha(a, b, cx, cy);
        }
      case TipoMarca.retangulo:
        if (pts.length < 2) break;
        final (x1, y1) = pts.first;
        final (x2, y2) = pts.last;
        linha(x1, y1, x2, y1);
        linha(x2, y1, x2, y2);
        linha(x2, y2, x1, y2);
        linha(x1, y2, x1, y1);
      case TipoMarca.circulo:
        if (pts.length < 2) break;
        final (x1, y1) = pts.first;
        final (x2, y2) = pts.last;
        final cx = (x1 + x2) / 2, cy = (y1 + y2) / 2;
        final rx = (x2 - x1).abs() / 2, ry = (y2 - y1).abs() / 2;
        const n = 72;
        for (var k = 0; k < n; k++) {
          final a1 = 2 * math.pi * k / n, a2 = 2 * math.pi * (k + 1) / n;
          linha(cx + rx * math.cos(a1), cy + ry * math.sin(a1), cx + rx * math.cos(a2), cy + ry * math.sin(a2));
        }
      case TipoMarca.livre:
        for (var k = 0; k + 1 < pts.length; k++) {
          linha(pts[k].$1, pts[k].$2, pts[k + 1].$1, pts[k + 1].$2);
        }
      case TipoMarca.texto:
        _texto(foto, m.texto, pts.first.$1, pts.first.$2, c, w, h);
    }
  }
  return Uint8List.fromList(img.encodeJpg(foto, quality: 85));
}

/// Texto sobre fundo escuro. A fonte da biblioteca não tem acentos: troca por letras simples.
void _texto(img.Image im, String s, double x, double y, img.Color cor, double w, double h) {
  final t = semAcentos(s).trim();
  if (t.isEmpty) return;
  final fonte = img.arial48;
  final escala = alturaTextoMarca(w, h) / fonte.lineHeight;
  // A fonte tem tamanho fixo: desenha numa imagem à parte e redimensiona.
  var larg = 0;
  for (final ch in t.codeUnits) {
    larg += fonte.characters[ch]?.xAdvance ?? fonte.base ~/ 2;
  }
  final pad = 10;
  var caixa = img.Image(width: larg + 2 * pad, height: fonte.lineHeight + pad, numChannels: 4);
  img.fill(caixa, color: img.ColorRgba8(0, 0, 0, 170));
  img.drawString(caixa, t, font: fonte, x: pad, y: pad ~/ 2, color: cor);
  final nw = math.max(1, (caixa.width * escala).round());
  final nh = math.max(1, (caixa.height * escala).round());
  caixa = img.copyResize(caixa, width: nw, height: nh, interpolation: img.Interpolation.average);
  img.compositeImage(im, caixa, dstX: x.round(), dstY: (y - nh / 2).round());
}

String semAcentos(String s) {
  const de = 'áàâãäéèêëíìîïóòôõöúùûüçñÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇÑ';
  const para = 'aaaaaeeeeiiiiooooouuuucnAAAAAEEEEIIIIOOOOOUUUUCN';
  final b = StringBuffer();
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    final i = de.indexOf(ch);
    if (i >= 0) {
      b.write(para[i]);
    } else if (r >= 32 && r < 127) {
      b.write(ch);
    } else if (r == 0xBA || r == 0xB0) {
      b.write('o');
    }
  }
  return b.toString();
}
