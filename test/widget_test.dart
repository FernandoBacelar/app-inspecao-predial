import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:inspecao_predial_ia/db.dart';
import 'package:inspecao_predial_ia/report/pdf_relatorio.dart';
import 'package:inspecao_predial_ia/report/texto_pdf.dart';

/// Gera uma "foto" sintética (parede com uma trinca) para testar o relatório.
File _fotoFalsa(Directory dir, String nome, int w, int h, int tom) {
  final im = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final v = (tom + (x + y) * 60 ~/ (w + h)).clamp(0, 255);
      im.setPixelRgb(x, y, v, v - 10 < 0 ? 0 : v - 10, v - 25 < 0 ? 0 : v - 25);
    }
  }
  img.drawLine(im, x1: w ~/ 5, y1: h ~/ 6, x2: w * 3 ~/ 5, y2: h * 5 ~/ 6,
      color: img.ColorRgb8(60, 50, 45), thickness: 6);
  img.drawLine(im, x1: w * 3 ~/ 5, y1: h * 5 ~/ 6, x2: w * 4 ~/ 5, y2: h - 1,
      color: img.ColorRgb8(60, 50, 45), thickness: 4);
  return File('${dir.path}/$nome.jpg')..writeAsBytesSync(img.encodeJpg(im, quality: 80));
}

void main() {
  test('texto do PDF mantém acentos e troca caracteres fora do Latin-1', () {
    expect(textoPdf('Infiltração — “parede”'), 'Infiltração - "parede"');
  });

  test('relatório inclui as fotos (e gera amostra para conferência)', () async {
    final dir = await Directory.systemTemp.createTemp('insp');
    final agora = DateTime(2026, 12, 6);
    var n = 0;
    Foto foto(int w, int h, int tom) {
      n++;
      return Foto(id: n, itemId: 1, numero: n, caminho: _fotoFalsa(dir, 'f$n', w, h, tom).path, criadoEm: agora);
    }

    Item item(String d, String r, String c, String p, List<Foto> f, {bool piso = false, bool parede = false, bool teto = false, String obs = ''}) =>
        Item(id: n, ambienteId: 1, descricao: d, recomendacao: r, criticidade: c, prazo: p,
            piso: piso, parede: parede, teto: teto, observacao: obs, criadoEm: agora, fotos: f);

    final areas = [
      RelArea('Subsolo 02', agora, [
        RelAmbiente('Estacionamento', false, [
          item('Vaga 202 - fissura na colmeia da laje.', 'Recomenda-se o tratamento da fissura, emassar e pintar novamente.',
              'Mínima', '6 meses', [foto(900, 1200, 170)], teto: true),
          item('Infiltração na parede próxima à vaga 201, com manchas de umidade e desplacamento da pintura.',
              'Recomenda-se o tratamento da infiltração, impermeabilização, emassamento e pintura.',
              'Média', '3 meses', [foto(1200, 900, 150), foto(1200, 900, 130)], parede: true,
              obs: 'Acesso pela vaga 201; síndico informou que a mancha aparece em dias de chuva.'),
          item('Trincas no piso de concreto na rampa de acesso.', 'Recomenda-se o tratamento das trincas do piso.',
              'Crítica', '1 mês', [foto(1200, 900, 120)], piso: true),
        ]),
        RelAmbiente('Hall elevadores', true, []),
        RelAmbiente('Casa de bombas', false, [
          item('Quadro elétrico sem identificação dos circuitos.', '', '', '', [foto(900, 1200, 160)], parede: true),
        ]),
      ], parecerTexto: 'Foram vistoriados 3 ambientes do Subsolo 02, com 4 patologias registradas, sendo 1 '
          'de criticidade Crítica (trincas no piso da rampa de acesso), que deve ser tratada com prioridade.\n\n'
          'As demais ocorrências são de manutenção corretiva e não comprometem o uso imediato do pavimento.'),
    ];

    final bytes = await montarPdf('Villaggio Del Mare', areas);
    final txt = latin1.decode(bytes);
    expect(RegExp(r'/Subtype\s*/Image').hasMatch(txt), isTrue, reason: 'foto ausente no PDF');

    // Amostra guardada pelo GitHub Actions para conferência visual
    await Directory('build').create(recursive: true);
    await File('build/amostra-relatorio.pdf').writeAsBytes(bytes);
    await dir.delete(recursive: true);
  });
}
