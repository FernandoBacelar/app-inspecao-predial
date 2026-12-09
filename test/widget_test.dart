import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:inspecao_predial_ia/db.dart';
import 'package:inspecao_predial_ia/exif.dart';
import 'package:inspecao_predial_ia/marcacao.dart';
import 'package:inspecao_predial_ia/report/pdf_relatorio.dart';
import 'package:inspecao_predial_ia/report/xlsx_relatorio.dart';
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
  test('lê a data em que a foto foi batida (EXIF)', () {
    // JPEG mínimo: SOI + APP1 Exif (TIFF little endian, IFD0 -> Exif IFD -> DateTimeOriginal) + EOI
    final tiff = <int>[
      0x49, 0x49, 0x2A, 0x00, 8, 0, 0, 0, // cabeçalho, IFD0 em 8
      1, 0, 0x69, 0x87, 4, 0, 1, 0, 0, 0, 26, 0, 0, 0, 0, 0, 0, 0, // IFD0: ponteiro do Exif IFD = 26
      1, 0, 0x03, 0x90, 2, 0, 20, 0, 0, 0, 44, 0, 0, 0, 0, 0, 0, 0, // Exif IFD: DateTimeOriginal em 44
      ...'2026:12:02 09:15:30'.codeUnits, 0,
    ];
    final tam = 2 + 6 + tiff.length;
    final jpg = Uint8List.fromList([
      0xFF, 0xD8, 0xFF, 0xE1, tam >> 8, tam & 0xFF, ...'Exif'.codeUnits, 0, 0, ...tiff, 0xFF, 0xD9,
    ]);
    expect(dataExif(jpg), DateTime(2026, 12, 2, 9, 15, 30));
    expect(dataExif(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9])), isNull);
  });

  test('texto do PDF mantém acentos e troca caracteres fora do Latin-1', () {
    expect(textoPdf('Infiltração — “parede”'), 'Infiltração - "parede"');
  });

  test('relatório inclui as fotos (e gera amostra para conferência)', () async {
    final dir = await Directory.systemTemp.createTemp('insp');
    final agora = DateTime(2026, 12, 6);
    var n = 0;
    Foto foto(int w, int h, int tom, {String marcas = ''}) {
      n++;
      return Foto(id: n, itemId: 1, numero: n, caminho: _fotoFalsa(dir, 'f$n', w, h, tom).path,
          criadoEm: agora.add(Duration(days: n ~/ 3, hours: n)), marcacoes: marcas);
    }
    final marcasExemplo = gravarMarcas([
      Marca(TipoMarca.seta, 'vermelho', [0.85, 0.15, 0.55, 0.45]),
      Marca(TipoMarca.circulo, 'amarelo', [0.3, 0.55, 0.7, 0.9]),
      Marca(TipoMarca.texto, 'branco', [0.08, 0.08], texto: 'Trinca'),
    ]);

    Item item(String d, String r, String c, String p, List<Foto> f, {bool piso = false, bool parede = false, bool teto = false, String obs = '', String resp = '', DateTime? prog}) =>
        Item(id: n, ambienteId: 1, descricao: d, recomendacao: r, criticidade: c, prazo: p,
            piso: piso, parede: parede, teto: teto, observacao: obs, responsavel: resp, dataProgramada: prog, criadoEm: agora, fotos: f);

    final areas = [
      RelArea('Subsolo 02', [
        RelAmbiente('Estacionamento', false, [
          item('Vaga 202 - fissura na colmeia da laje.', 'Recomenda-se o tratamento da fissura, emassar e pintar novamente.',
              'Mínima', '6 meses', [foto(900, 1200, 170)], teto: true),
          item('Infiltração na parede próxima à vaga 201, com manchas de umidade e desplacamento da pintura.',
              'Recomenda-se o tratamento da infiltração, impermeabilização, emassamento e pintura.',
              'Média', '3 meses', [foto(1200, 900, 150), foto(1200, 900, 130)], parede: true,
              resp: 'Zeladoria', prog: DateTime(2027, 1, 15),
              obs: 'Acesso pela vaga 201; síndico informou que a mancha aparece em dias de chuva.'),
          item('Trincas no piso de concreto na rampa de acesso.', 'Recomenda-se o tratamento das trincas do piso.',
              'Crítica', '1 mês', [foto(1200, 900, 120, marcas: marcasExemplo)], piso: true),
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

    // Excel da lista: precisa ser um zip válido com a planilha
    final xlsx = montarXlsx('Villaggio Del Mare', areas);
    final zip = ZipDecoder().decodeBytes(xlsx);
    expect(zip.findFile('xl/worksheets/sheet1.xml'), isNotNull);
    await File('build/amostra-relatorio.xlsx').writeAsBytes(xlsx);

    // ---------- Reinspeção: 4 situações, fotos novas (uma marcada)
    final its = areas.first.ambientes.expand((a) => a.itens).toList();
    final entradas = [
      EntradaReinsp(area: 'Subsolo 02', ambiente: 'Estacionamento', item: its[0], situacao: 'Corrigida',
          observacao: 'Fissura tratada e pintura refeita.', fotosNovas: [
        Foto(id: 101, itemId: 1, numero: 1, caminho: _fotoFalsa(dir, 'r1', 900, 1200, 200).path,
            criadoEm: DateTime(2027, 3, 10), reinsp: true),
      ]),
      EntradaReinsp(area: 'Subsolo 02', ambiente: 'Estacionamento', item: its[1], situacao: 'Parcial',
          observacao: 'Pintura refeita, mas a mancha de umidade voltou no rodapé.', fotosNovas: [
        Foto(id: 102, itemId: 2, numero: 2, caminho: _fotoFalsa(dir, 'r2', 1200, 900, 140).path,
            criadoEm: DateTime(2027, 3, 11), reinsp: true, marcacoes: marcasExemplo),
      ]),
      EntradaReinsp(area: 'Subsolo 02', ambiente: 'Estacionamento', item: its[2], situacao: 'Pendente',
          observacao: 'Nenhuma intervenção.'),
      EntradaReinsp(area: 'Subsolo 02', ambiente: 'Casa de bombas', item: its[3], situacao: 'Não verificada',
          observacao: 'Casa de bombas fechada no dia.'),
    ];
    final pdfR = await montarPdfReinspecao('Villaggio Del Mare', 'Reinspeção 1 - mar/2027', entradas);
    expect(RegExp(r'/Subtype\s*/Image').hasMatch(latin1.decode(pdfR)), isTrue);
    await File('build/amostra-reinspecao.pdf').writeAsBytes(pdfR);
    final xlsxR = montarXlsxReinspecao('Villaggio Del Mare', 'Reinspeção 1 - mar/2027', entradas);
    expect(ZipDecoder().decodeBytes(xlsxR).findFile('xl/worksheets/sheet1.xml'), isNotNull);
    await File('build/amostra-reinspecao.xlsx').writeAsBytes(xlsxR);
    await dir.delete(recursive: true);
  });

  test('marcações: gravar/ler e desenhar na foto', () async {
    final dir = await Directory.systemTemp.createTemp('marca');
    final f = _fotoFalsa(dir, 'm', 1200, 900, 200);
    final json = gravarMarcas([
      Marca(TipoMarca.seta, 'vermelho', [0.1, 0.1, 0.5, 0.5]),
      Marca(TipoMarca.retangulo, 'amarelo', [0.6, 0.6, 0.9, 0.9]),
      Marca(TipoMarca.livre, 'branco', [0.1, 0.9, 0.2, 0.8, 0.3, 0.9]),
      Marca(TipoMarca.circulo, 'vermelho', [0.6, 0.1, 0.9, 0.4]),
      Marca(TipoMarca.texto, 'vermelho', [0.05, 0.7], texto: 'Infiltração'),
    ]);
    expect(lerMarcas(json).length, 5);
    expect(lerMarcas(''), isEmpty);
    expect(lerMarcas('lixo'), isEmpty);
    final orig = f.readAsBytesSync();
    expect(aplicarMarcacoes(orig, ''), same(orig));
    final saida = aplicarMarcacoes(orig, json);
    final im = img.decodeJpg(saida)!;
    expect(im.width, 1200);
    // meio da seta (0.3, 0.3) tem que estar vermelho
    final px = im.getPixel(360, 270);
    expect(px.r > 150 && px.g < 110 && px.b < 110, isTrue, reason: 'cor no meio da seta: $px');
    await dir.delete(recursive: true);
  });
}
