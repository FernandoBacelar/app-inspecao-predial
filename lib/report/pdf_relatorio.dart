import 'dart:io';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../db.dart';
import '../widgets/comum.dart' show dataNumerica, periodoTexto;
import '../marcacao.dart';
import 'texto_pdf.dart';

/// Dados de uma área para o relatório (objetos simples, podem ir para outro isolate).
class RelAmbiente {
  final String nome;
  final bool semPatologias;
  final List<Item> itens;
  RelAmbiente(this.nome, this.semPatologias, this.itens);

  bool get inspecionado => semPatologias || itens.isNotEmpty;
}

class RelArea {
  final String nome;
  final List<RelAmbiente> ambientes;
  /// Parecer escrito (opcional); aparece abaixo do quadro resumo.
  final String parecerTexto;
  RelArea(this.nome, this.ambientes, {this.parecerTexto = ''});

  bool get comPontos => ambientes.any((a) => a.itens.isNotEmpty);
  Iterable<Item> get itens => ambientes.expand((a) => a.itens);
  Iterable<Foto> get fotos => itens.expand((i) => i.fotos);
}

/// Primeira e última foto: o período da vistoria.
(DateTime?, DateTime?) periodoFotos(Iterable<Foto> fotos) {
  DateTime? a, b;
  for (final f in fotos) {
    if (a == null || f.criadoEm.isBefore(a)) a = f.criadoEm;
    if (b == null || f.criadoEm.isAfter(b)) b = f.criadoEm;
  }
  return (a, b);
}

// ------------------------------------------------------------------ estilo

const _engenheiro = 'FERNANDO BACELAR';
const _crea = 'CREA-CE 41.422 D';
const _fone = '98211.4587';

final _marinho = PdfColor.fromInt(0xFF12355B);
final _marinhoClaro = PdfColor.fromInt(0xFF1E5C8C);
final _ambar = PdfColor.fromInt(0xFFF2A541);
final _verde = PdfColor.fromInt(0xFF2E9D5B);
final _vermelho = PdfColor.fromInt(0xFFD64545);
final _cinzaTexto = PdfColor.fromInt(0xFF5B6675);
final _cinzaLinha = PdfColor.fromInt(0xFFD5DCE5);
final _fundoClaro = PdfColor.fromInt(0xFFF1F4F8);
final _fundoFoto = PdfColor.fromInt(0xFFE6EBF1);
final _azulSuave = PdfColor.fromInt(0xFFC9D6E5);

PdfColor _corCrit(String c) => switch (c) {
      'Mínima' => _verde,
      'Média' => _ambar,
      'Crítica' => _vermelho,
      _ => _cinzaTexto,
    };

pw.TextStyle _st(double tam, {bool negrito = false, PdfColor? cor, double? espaco, bool italico = false}) =>
    pw.TextStyle(
      fontSize: tam,
      fontWeight: negrito ? pw.FontWeight.bold : pw.FontWeight.normal,
      fontStyle: italico ? pw.FontStyle.italic : pw.FontStyle.normal,
      color: cor,
      letterSpacing: espaco,
      lineSpacing: 1.2,
    );

pw.Widget _t(String s,
        {double tam = 8,
        bool negrito = false,
        PdfColor? cor,
        pw.TextAlign? alinhar,
        int? maxLinhas,
        double? espaco,
        bool italico = false}) =>
    pw.Text(textoPdf(s),
        style: _st(tam, negrito: negrito, cor: cor, espaco: espaco, italico: italico),
        textAlign: alinhar,
        maxLines: maxLinhas);

/// Pílula colorida (criticidade, nº da foto).
pw.Widget _pilula(String s, PdfColor fundo, {PdfColor? cor, double tam = 6.8}) => pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2.2),
      decoration: pw.BoxDecoration(color: fundo, borderRadius: pw.BorderRadius.circular(8)),
      child: _t(s.toUpperCase(), tam: tam, negrito: true, cor: cor ?? PdfColors.white, espaco: 0.3),
    );

/// Título de seção com barra âmbar à esquerda.
pw.Widget _tituloSecao(String numero, String titulo) => pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 8),
      child: pw.Row(children: [
        pw.Container(width: 4, height: 16, color: _ambar),
        pw.SizedBox(width: 6),
        if (numero.isNotEmpty) _t('$numero  ', tam: 11, negrito: true, cor: _ambar),
        _t(titulo.toUpperCase(), tam: 11, negrito: true, cor: _marinho, espaco: 0.6),
      ]),
    );

// ------------------------------------------------------------------ documento

const _margem = pw.EdgeInsets.fromLTRB(30, 26, 30, 22);

/// Monta o PDF completo. Roda fora da interface (Isolate.run).
Future<Uint8List> montarPdf(String obra, List<RelArea> areas) async {
  final doc = pw.Document(title: 'Relatório de Inspeção Predial - $obra', author: 'Eng. Fernando Bacelar');
  final imagens = _CacheImagens();

  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: pw.EdgeInsets.zero,
    build: (ctx) => _capa(ctx, obra, areas),
  ));

  for (final area in areas) {
    pw.Widget cab(pw.Context ctx) => _cabecalho(obra, area);

    // ---------- Parte 1: quadro resumo
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: _margem,
      header: cab,
      footer: _rodape,
      build: (ctx) => [
        _tituloSecao('1', 'Quadro resumo das patologias'),
        _tabela(area),
        pw.SizedBox(height: 16),
        _parecer(area.comPontos),
        if (area.parecerTexto.trim().isNotEmpty) ...[
          pw.SizedBox(height: 12),
          _conclusao(area.parecerTexto.trim()),
        ],
        pw.SizedBox(height: 46),
        _assinaturas(),
      ],
    ));

    // ---------- Parte 2: relatório fotográfico (4 fichas por página, 2 x 2)
    final fichas = <pw.Widget>[];
    for (final amb in area.ambientes) {
      for (final it in amb.itens) {
        // até 2 fotos por ficha; se houver mais, a patologia continua na ficha seguinte
        final grupos = <List<Foto>>[];
        for (var i = 0; i < it.fotos.length; i += 2) {
          grupos.add(it.fotos.sublist(i, i + 2 > it.fotos.length ? it.fotos.length : i + 2));
        }
        if (grupos.isEmpty) grupos.add(const []);
        for (var g = 0; g < grupos.length; g++) {
          fichas.add(_ficha(area, amb, it, grupos[g], imagens, continuacao: g > 0));
        }
      }
    }
    for (var i = 0; i < fichas.length; i += 4) {
      final pagina = fichas.sublist(i, i + 4 > fichas.length ? fichas.length : i + 4);
      final primeira = i == 0;
      pw.Widget celula(int k) => k < pagina.length ? pagina[k] : pw.SizedBox();
      doc.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: _margem,
        build: (ctx) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
          cab(ctx),
          if (primeira) _tituloSecao('2', 'Relatório fotográfico'),
          pw.Expanded(
            child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
              pw.Expanded(child: celula(0)),
              pw.SizedBox(width: 12),
              pw.Expanded(child: celula(1)),
            ]),
          ),
          pw.SizedBox(height: 12),
          pw.Expanded(
            child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
              pw.Expanded(child: celula(2)),
              pw.SizedBox(width: 12),
              pw.Expanded(child: celula(3)),
            ]),
          ),
          _rodape(ctx),
        ]),
      ));
    }
  }
  return doc.save();
}

/// Lê cada foto uma vez só.
class _CacheImagens {
  final _m = <String, pw.MemoryImage?>{};
  /// A foto como vai para o relatório: com as marcações desenhadas, se houver.
  pw.MemoryImage? obter(Foto f) => _m.putIfAbsent('${f.caminho}|${f.marcacoes}', () {
        try {
          final b = File(f.caminho).readAsBytesSync();
          return pw.MemoryImage(f.marcada ? aplicarMarcacoes(b, f.marcacoes) : b);
        } catch (_) {
          return null;
        }
      });
}

// ------------------------------------------------------------------ capa

pw.Widget _capa(pw.Context ctx, String obra, List<RelArea> areas) {
  final ambientes = areas.expand((a) => a.ambientes).where((a) => a.inspecionado).length;
  final itens = areas.expand((a) => a.itens).toList();
  final fotos = itens.fold<int>(0, (s, i) => s + i.fotos.length);
  final comPontos = areas.any((a) => a.comPontos);
  int qtd(String c) => itens.where((i) => i.criticidade == c).length;
  final (ini, fim) = periodoFotos(areas.expand((a) => a.fotos));

  pw.Widget numero(String valor, String rotulo) => pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.symmetric(vertical: 14, horizontal: 12),
          decoration: pw.BoxDecoration(color: _fundoClaro, borderRadius: pw.BorderRadius.circular(10)),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            _t(valor, tam: 26, negrito: true, cor: _marinho),
            pw.SizedBox(height: 2),
            _t(rotulo.toUpperCase(), tam: 7, negrito: true, cor: _cinzaTexto, espaco: 0.6),
          ]),
        ),
      );

  final maxCrit = [qtd('Mínima'), qtd('Média'), qtd('Crítica'), 1].reduce((a, b) => a > b ? a : b);
  pw.Widget barra(String c) {
    final n = qtd(c);
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 7),
      child: pw.Row(children: [
        pw.SizedBox(width: 60, child: _t(c, tam: 9, negrito: true, cor: _marinho)),
        pw.Expanded(
          child: pw.Container(
            height: 12,
            decoration: pw.BoxDecoration(color: _fundoClaro, borderRadius: pw.BorderRadius.circular(6)),
            child: n == 0
                ? null
                : pw.Row(children: [
                    pw.Expanded(
                      flex: n,
                      child: pw.Container(
                        height: 12,
                        decoration: pw.BoxDecoration(color: _corCrit(c), borderRadius: pw.BorderRadius.circular(6)),
                      ),
                    ),
                    if (maxCrit > n) pw.Expanded(flex: maxCrit - n, child: pw.SizedBox()),
                  ]),
          ),
        ),
        pw.SizedBox(width: 30, child: _t('$n', tam: 10, negrito: true, cor: _marinho, alinhar: pw.TextAlign.right)),
      ]),
    );
  }

  return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
    // Faixa azul-marinho
    pw.Container(
      height: 330,
      color: _marinho,
      padding: const pw.EdgeInsets.fromLTRB(44, 50, 44, 34),
      child: pw.Stack(children: [
        pw.Positioned(right: 0, bottom: 0, child: _predios()),
        pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Row(children: [
            pw.Container(width: 28, height: 3, color: _ambar),
            pw.SizedBox(width: 8),
            _t('RELATÓRIO TÉCNICO', tam: 9, negrito: true, cor: _ambar, espaco: 2),
          ]),
          pw.SizedBox(height: 14),
          _t('INSPEÇÃO', tam: 34, negrito: true, cor: PdfColors.white, espaco: 1),
          _t('PREDIAL', tam: 34, negrito: true, cor: PdfColors.white, espaco: 1),
          pw.Spacer(),
          _t('IMÓVEL', tam: 8, negrito: true, cor: _ambar, espaco: 1.5),
          pw.SizedBox(height: 3),
          pw.SizedBox(
            width: 330,
            child: _t(obra.toUpperCase(), tam: 20, negrito: true, cor: PdfColors.white, maxLinhas: 2),
          ),
          pw.SizedBox(height: 10),
          pw.SizedBox(
            width: 330,
            child: _t(areas.map((a) => a.nome).join('  -  '), tam: 10, cor: _azulSuave, maxLinhas: 2),
          ),
          pw.SizedBox(height: 4),
          if (ini != null) _t('Vistoria realizada ${periodoTexto(ini, fim, longo: true)}', tam: 10, cor: _azulSuave),
        ]),
      ]),
    ),
    pw.Container(height: 5, color: _ambar),
    // Resumo
    pw.Expanded(
      child: pw.Padding(
        padding: const pw.EdgeInsets.fromLTRB(44, 30, 44, 0),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
          _tituloSecao('', 'Resumo da vistoria'),
          pw.SizedBox(height: 4),
          pw.Row(children: [
            numero('${areas.length}', areas.length == 1 ? 'Área vistoriada' : 'Áreas vistoriadas'),
            pw.SizedBox(width: 10),
            numero('$ambientes', 'Ambientes'),
            pw.SizedBox(width: 10),
            numero('${itens.length}', 'Patologias'),
            pw.SizedBox(width: 10),
            numero('$fotos', 'Fotos'),
          ]),
          pw.SizedBox(height: 22),
          _t('PATOLOGIAS POR CRITICIDADE', tam: 8, negrito: true, cor: _cinzaTexto, espaco: 0.8),
          pw.SizedBox(height: 10),
          barra('Crítica'),
          barra('Média'),
          barra('Mínima'),
          pw.SizedBox(height: 18),
          _parecer(comPontos),
          pw.Spacer(),
          // Responsável técnico
          pw.Container(
            padding: const pw.EdgeInsets.all(14),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: _cinzaLinha, width: 0.8),
              borderRadius: pw.BorderRadius.circular(10),
            ),
            child: pw.Row(children: [
              pw.Container(
                width: 38,
                height: 38,
                decoration: pw.BoxDecoration(color: _marinho, shape: pw.BoxShape.circle),
                alignment: pw.Alignment.center,
                child: _t('FB', tam: 13, negrito: true, cor: _ambar),
              ),
              pw.SizedBox(width: 12),
              pw.Expanded(
                child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                  _t('RESPONSÁVEL TÉCNICO', tam: 7, negrito: true, cor: _cinzaTexto, espaco: 0.8),
                  pw.SizedBox(height: 2),
                  _t('Eng. Fernando Bacelar', tam: 12, negrito: true, cor: _marinho),
                  _t('$_crea  -  $_fone', tam: 9, cor: _cinzaTexto),
                ]),
              ),
            ]),
          ),
          pw.SizedBox(height: 14),
          _rodape(ctx),
          pw.SizedBox(height: 18),
        ]),
      ),
    ),
  ]);
}

/// Silhueta de prédios para a capa (desenho simples).
pw.Widget _predios() {
  final cor = PdfColor.fromInt(0xFF1B4672);
  pw.Widget torre(double l, double a) => pw.Container(
        width: l,
        height: a,
        margin: const pw.EdgeInsets.only(left: 6),
        color: cor,
      );
  return pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
    torre(34, 90),
    torre(48, 160),
    torre(30, 120),
    torre(56, 210),
    torre(38, 140),
  ]);
}

// ------------------------------------------------------------------ cabeçalho / rodapé

pw.Widget _cabecalho(String obra, RelArea area) {
  String periodo() {
    final (a, b) = periodoFotos(area.fotos);
    if (a == null) return '-';
    final s = dataNumerica(a), e = dataNumerica(b!);
    return s == e ? s : '$s a $e';
  }

  pw.Widget info(String rotulo, String valor, {int flex = 1}) => pw.Expanded(
        flex: flex,
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          _t(rotulo, tam: 6, negrito: true, cor: _cinzaTexto, espaco: 0.8),
          pw.SizedBox(height: 1.5),
          _t(valor.toUpperCase(), tam: 8.5, negrito: true, cor: _marinho, maxLinhas: 1),
        ]),
      );
  return pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 12),
    child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: pw.BoxDecoration(
          color: _marinho,
          borderRadius: const pw.BorderRadius.only(topLeft: pw.Radius.circular(8), topRight: pw.Radius.circular(8)),
        ),
        child: pw.Row(children: [
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            _t('RELATÓRIO DE INSPEÇÃO PREDIAL', tam: 11, negrito: true, cor: PdfColors.white, espaco: 0.8),
            _t('ENGENHEIRO $_engenheiro', tam: 7.5, negrito: true, cor: _ambar, espaco: 1),
          ]),
          pw.Spacer(),
          _t(_crea, tam: 7.5, cor: _azulSuave),
        ]),
      ),
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: pw.BoxDecoration(
          color: _fundoClaro,
          border: pw.Border(bottom: pw.BorderSide(color: _ambar, width: 2)),
        ),
        child: pw.Row(children: [
          info('IMÓVEL', obra, flex: 5),
          info('ÁREA VISTORIADA', area.nome, flex: 4),
          info('PERÍODO DA VISTORIA', periodo(), flex: 3),
        ]),
      ),
    ]),
  );
}

pw.Widget _rodape(pw.Context ctx) => pw.Container(
      margin: const pw.EdgeInsets.only(top: 8),
      padding: const pw.EdgeInsets.only(top: 4),
      decoration: pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: _cinzaLinha, width: 0.8))),
      child: pw.Row(children: [
        _t(_engenheiro, tam: 7.5, negrito: true, cor: _marinho),
        _t('  -  $_crea  -  $_fone', tam: 7.5, cor: _cinzaTexto),
        pw.Spacer(),
        _t('Página ${ctx.pageNumber} de ${ctx.pagesCount}', tam: 7.5, negrito: true, cor: _marinho),
      ]),
    );

// ------------------------------------------------------------------ quadro resumo

pw.Widget _tabela(RelArea area) {
  const cab = [
    'AMBIENTE', 'PISO', 'PAREDE', 'TETO', 'DESCRIÇÃO DA PATOLOGIA',
    'RECOMENDAÇÕES TÉCNICAS', 'FOTO', 'CRITICIDADE', 'PRAZO', 'DATA PROGRAMADA', 'RESPONSÁVEL',
  ];
  pw.Widget cel(pw.Widget filho, {bool centro = false}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: centro ? pw.Center(child: filho) : filho,
      );
  pw.Widget marca(bool v) => v
      ? pw.Container(
          width: 10,
          height: 10,
          decoration: pw.BoxDecoration(color: _marinho, borderRadius: pw.BorderRadius.circular(2)),
          alignment: pw.Alignment.center,
          child: _t('X', tam: 6.5, negrito: true, cor: PdfColors.white),
        )
      : pw.SizedBox();

  final linhas = <pw.TableRow>[
    pw.TableRow(
      repeat: true,
      decoration: pw.BoxDecoration(color: _marinho),
      children: [
        for (final c in cab)
          cel(_t(c, tam: 5.6, negrito: true, cor: PdfColors.white, alinhar: pw.TextAlign.center), centro: true),
      ],
    ),
  ];

  var zebra = false;
  for (final amb in area.ambientes) {
    if (!amb.inspecionado) continue;
    zebra = !zebra;
    final fundo = pw.BoxDecoration(color: zebra ? PdfColors.white : _fundoClaro);
    if (amb.itens.isEmpty) {
      linhas.add(pw.TableRow(decoration: fundo, children: [
        cel(_t(amb.nome.toUpperCase(), tam: 6.4, negrito: true, cor: _marinho)),
        cel(pw.SizedBox()),
        cel(pw.SizedBox()),
        cel(pw.SizedBox()),
        cel(_t('Inspecionado - sem patologias aparentes', tam: 7, cor: _verde, italico: true)),
        cel(_t('-', tam: 7, cor: _cinzaTexto), centro: true),
        cel(_t('-', tam: 7, cor: _cinzaTexto), centro: true),
        cel(_pilula('OK', _verde, tam: 6), centro: true),
        cel(_t('-', tam: 7, cor: _cinzaTexto), centro: true),
        cel(_t('-', tam: 7, cor: _cinzaTexto), centro: true),
        cel(_t('-', tam: 7, cor: _cinzaTexto), centro: true),
      ]));
      continue;
    }
    var primeira = true;
    for (final it in amb.itens) {
      linhas.add(pw.TableRow(decoration: fundo, children: [
        cel(primeira ? _t(amb.nome.toUpperCase(), tam: 6.4, negrito: true, cor: _marinho) : pw.SizedBox()),
        cel(marca(it.piso), centro: true),
        cel(marca(it.parede), centro: true),
        cel(marca(it.teto), centro: true),
        cel(_t(it.descricao, tam: 7)),
        cel(_t(it.recomendacao, tam: 7)),
        cel(
            _t(it.fotos.map((f) => '${f.numero}').join(', '),
                tam: 7, negrito: true, cor: _marinhoClaro, alinhar: pw.TextAlign.center),
            centro: true),
        cel(it.criticidade.isEmpty ? pw.SizedBox() : _pilula(it.criticidade, _corCrit(it.criticidade), tam: 6),
            centro: true),
        cel(_t(it.prazo, tam: 7, alinhar: pw.TextAlign.center), centro: true),
        cel(_t(it.dataProgramada == null ? '' : dataNumerica(it.dataProgramada!), tam: 7, alinhar: pw.TextAlign.center),
            centro: true),
        cel(_t(it.responsavel, tam: 7, alinhar: pw.TextAlign.center), centro: true),
      ]));
      primeira = false;
    }
  }
  if (linhas.length == 1) {
    linhas.add(pw.TableRow(children: [
      cel(_t('Nenhum ambiente inspecionado', tam: 7, italico: true)),
      for (var i = 0; i < 10; i++) cel(pw.SizedBox()),
    ]));
  }
  return pw.Table(
    border: pw.TableBorder(
      horizontalInside: pw.BorderSide(color: _cinzaLinha, width: 0.5),
      verticalInside: pw.BorderSide(color: _cinzaLinha, width: 0.5),
      bottom: pw.BorderSide(color: _marinho, width: 1),
      left: pw.BorderSide(color: _cinzaLinha, width: 0.5),
      right: pw.BorderSide(color: _cinzaLinha, width: 0.5),
    ),
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
    columnWidths: const {
      0: pw.FlexColumnWidth(1.75),
      1: pw.FlexColumnWidth(0.55),
      2: pw.FlexColumnWidth(0.75),
      3: pw.FlexColumnWidth(0.55),
      4: pw.FlexColumnWidth(2.55),
      5: pw.FlexColumnWidth(2.7),
      6: pw.FlexColumnWidth(0.75),
      7: pw.FlexColumnWidth(1.05),
      8: pw.FlexColumnWidth(0.8),
      9: pw.FlexColumnWidth(1.0),
      10: pw.FlexColumnWidth(1.3),
    },
    children: linhas,
  );
}

pw.Widget _conclusao(String texto) => pw.Container(
      padding: const pw.EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: pw.BoxDecoration(
        color: _fundoClaro,
        border: pw.Border(left: pw.BorderSide(color: _marinho, width: 3)),
      ),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        _t('CONCLUSÃO', tam: 9, negrito: true, cor: _marinho, espaco: 0.5),
        pw.SizedBox(height: 5),
        for (final par in texto.split(RegExp(r'\n\s*\n')))
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 4),
            child: _t(par.trim(), tam: 9, alinhar: pw.TextAlign.justify),
          ),
      ]),
    );

pw.Widget _parecer(bool comPontos) {
  pw.Widget opcao(String texto, bool marcada, PdfColor cor) => pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: pw.BoxDecoration(
            color: marcada ? cor : PdfColors.white,
            borderRadius: pw.BorderRadius.circular(8),
            border: pw.Border.all(color: marcada ? cor : _cinzaLinha, width: 0.8),
          ),
          child: pw.Row(children: [
            pw.Container(
              width: 11,
              height: 11,
              decoration: pw.BoxDecoration(
                color: PdfColors.white,
                borderRadius: pw.BorderRadius.circular(2),
                border: pw.Border.all(color: marcada ? PdfColors.white : _cinzaTexto, width: 0.8),
              ),
              alignment: pw.Alignment.center,
              child: marcada ? _t('X', tam: 8, negrito: true, cor: cor) : null,
            ),
            pw.SizedBox(width: 7),
            _t(texto, tam: 8.5, negrito: true, cor: marcada ? PdfColors.white : _cinzaTexto),
          ]),
        ),
      );
  return pw.Row(children: [
    pw.SizedBox(width: 112, child: _t('PARECER DA VISTORIA', tam: 9, negrito: true, cor: _marinho, espaco: 0.5)),
    opcao('COM PONTOS A CORRIGIR', comPontos, _vermelho),
    pw.SizedBox(width: 8),
    opcao('SEM PONTOS A CORRIGIR', !comPontos, _verde),
  ]);
}

pw.Widget _assinaturas() {
  pw.Widget campo(String titulo, String detalhe) => pw.Expanded(
        child: pw.Column(children: [
          pw.Container(margin: const pw.EdgeInsets.symmetric(horizontal: 18), height: 0.8, color: _marinho),
          pw.SizedBox(height: 4),
          _t(titulo, tam: 8, negrito: true, cor: _marinho, espaco: 0.5),
          _t(detalhe, tam: 7, cor: _cinzaTexto),
        ]),
      );
  return pw.Row(children: [
    campo('ASSINATURA DO CLIENTE', 'Síndico / responsável'),
    campo('ASSINATURA DO RESPONSÁVEL', 'Eng. Fernando Bacelar - $_crea'),
  ]);
}

// ------------------------------------------------------------------ fichas fotográficas

pw.Widget _ficha(RelArea area, RelAmbiente amb, Item it, List<Foto> fotos, _CacheImagens cache,
    {bool continuacao = false}) {
  final imgs = <pw.Widget>[];
  for (final f in fotos) {
    final img = cache.obter(f);
    imgs.add(pw.Expanded(
      child: pw.Padding(
        padding: const pw.EdgeInsets.fromLTRB(3, 3, 3, 4),
        child: pw.Column(children: [
          pw.Expanded(
            child: img == null
                ? pw.Center(child: _t('Foto ${f.numero} não encontrada', tam: 7, cor: _cinzaTexto))
                : pw.Center(child: pw.Image(img, fit: pw.BoxFit.contain, alignment: pw.Alignment.center)),
          ),
          pw.SizedBox(height: 3),
          // número e data em que a foto foi batida
          _pilula('Foto ${f.numero}  -  ${dataNumerica(f.criadoEm)}', _marinho, tam: 6.2),
        ]),
      ),
    ));
  }
  final locais = [if (it.piso) 'Piso', if (it.parede) 'Parede', if (it.teto) 'Teto'];

  pw.Widget rotulo(String s) => _t(s, tam: 6, negrito: true, cor: _cinzaTexto, espaco: 0.8);

  return pw.Container(
    decoration: pw.BoxDecoration(
      color: PdfColors.white,
      borderRadius: pw.BorderRadius.circular(8),
      border: pw.Border.all(color: _cinzaLinha, width: 0.8),
    ),
    child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      // Foto(s) com etiquetas
      pw.Expanded(
        child: pw.Container(
        decoration: pw.BoxDecoration(
          color: _fundoFoto,
          borderRadius: const pw.BorderRadius.only(topLeft: pw.Radius.circular(8), topRight: pw.Radius.circular(8)),
        ),
        child: pw.Stack(fit: pw.StackFit.expand, children: [
          imgs.isEmpty
              ? pw.Center(child: _t('SEM FOTO', tam: 8, negrito: true, cor: _cinzaTexto, espaco: 1))
              : pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: imgs),
          if (it.criticidade.isNotEmpty)
            pw.Positioned(right: 6, top: 6, child: _pilula(it.criticidade, _corCrit(it.criticidade))),
        ]),
      )),
      // Faixa de local
      pw.Container(
        color: _marinho,
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: pw.Row(children: [
          pw.Expanded(
            child: _t('${area.nome} > ${amb.nome}'.toUpperCase() + (continuacao ? '  (cont.)' : ''),
                tam: 7.2, negrito: true, cor: PdfColors.white, maxLinhas: 1),
          ),
          if (locais.isNotEmpty) _t(locais.join(' / ').toUpperCase(), tam: 6.5, negrito: true, cor: _ambar),
        ]),
      ),
      // Textos
      pw.SizedBox(
        height: it.observacao.trim().isEmpty ? 92 : 122,
        child: pw.Padding(
          padding: const pw.EdgeInsets.fromLTRB(8, 6, 8, 4),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            rotulo('DESCRIÇÃO'),
            pw.SizedBox(height: 1.5),
            _t(it.descricao.isEmpty ? '-' : it.descricao, tam: 7.6, maxLinhas: 3),
            pw.SizedBox(height: 5),
            rotulo('RECOMENDAÇÃO TÉCNICA'),
            pw.SizedBox(height: 1.5),
            _t(it.recomendacao.isEmpty ? '-' : it.recomendacao, tam: 7.6, maxLinhas: 3, cor: _marinho),
            if (it.observacao.trim().isNotEmpty) ...[
              pw.SizedBox(height: 5),
              rotulo('OBSERVAÇÕES'),
              pw.SizedBox(height: 1.5),
              _t(it.observacao.trim(), tam: 7.2, maxLinhas: 2, italico: true),
            ],
          ]),
        ),
      ),
      // Rodapé da ficha
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: pw.BoxDecoration(
          color: _fundoClaro,
          borderRadius:
              const pw.BorderRadius.only(bottomLeft: pw.Radius.circular(8), bottomRight: pw.Radius.circular(8)),
        ),
        child: pw.Row(children: [
          rotulo('PRAZO  '),
          _t(it.prazo.isEmpty ? '-' : it.prazo, tam: 7.5, negrito: true, cor: _marinho),
        ]),
      ),
    ]),
  );
}

// ==================================================================== reinspeção

PdfColor _corSituacao(String s) => switch (s) {
      'Corrigida' => _verde,
      'Parcial' => _ambar,
      'Pendente' => _vermelho,
      _ => _cinzaTexto,
    };

String _periodoNum(Iterable<Foto> fotos) {
  final (a, b) = periodoFotos(fotos);
  if (a == null) return '-';
  final s = dataNumerica(a), e = dataNumerica(b!);
  return s == e ? s : '$s a $e';
}

/// Relatório de reinspeção: capa com o resumo, lista da situação de cada
/// patologia (paisagem) e fichas de antes e depois (retrato).
Future<Uint8List> montarPdfReinspecao(String obra, String nome, List<EntradaReinsp> entradas) async {
  final doc = pw.Document(title: 'Relatório de Reinspeção - $obra', author: 'Eng. Fernando Bacelar');
  final imagens = _CacheImagens();
  final periodo = _periodoNum(entradas.expand((e) => e.fotosNovas));

  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: pw.EdgeInsets.zero,
    build: (ctx) => _capaReinsp(ctx, obra, nome, entradas),
  ));

  pw.Widget cab(pw.Context ctx) => _cabecalhoReinsp(obra, nome, periodo);

  // ---------- Parte 1: situação das patologias
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4.landscape,
    margin: _margem,
    header: cab,
    footer: _rodape,
    build: (ctx) => [
      _tituloSecao('1', 'Situação das patologias'),
      _tabelaReinsp(entradas),
      pw.SizedBox(height: 46),
      _assinaturas(),
    ],
  ));

  // ---------- Parte 2: antes e depois (3 fichas por página)
  final fichas = [
    for (final e in entradas)
      if (e.verificada || e.fotosNovas.isNotEmpty) _fichaReinsp(e, imagens),
  ];
  for (var i = 0; i < fichas.length; i += 3) {
    final pagina = fichas.sublist(i, i + 3 > fichas.length ? fichas.length : i + 3);
    final primeira = i == 0;
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: _margem,
      build: (ctx) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        cab(ctx),
        if (primeira) _tituloSecao('2', 'Antes e depois'),
        for (var k = 0; k < 3; k++) ...[
          if (k > 0) pw.SizedBox(height: 10),
          pw.Expanded(child: k < pagina.length ? pagina[k] : pw.SizedBox()),
        ],
        _rodape(ctx),
      ]),
    ));
  }
  return doc.save();
}

pw.Widget _capaReinsp(pw.Context ctx, String obra, String nome, List<EntradaReinsp> e) {
  int qtd(String s) => e.where((x) => x.situacao == s).length;
  final corrigidas = qtd('Corrigida'), parciais = qtd('Parcial'), pendentes = qtd('Pendente');
  final avaliadas = corrigidas + parciais + pendentes;
  final pct = avaliadas == 0 ? 0 : (100 * corrigidas / avaliadas).round();
  final (ri, rf) = periodoFotos(e.expand((x) => x.fotosNovas));
  final (vi, vf) = periodoFotos(e.expand((x) => x.item.fotos));

  pw.Widget numero(String valor, String rotulo, PdfColor cor) => pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.symmetric(vertical: 12, horizontal: 10),
          decoration: pw.BoxDecoration(color: _fundoClaro, borderRadius: pw.BorderRadius.circular(10)),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            _t(valor, tam: 24, negrito: true, cor: cor),
            pw.SizedBox(height: 2),
            _t(rotulo.toUpperCase(), tam: 6.8, negrito: true, cor: _cinzaTexto, espaco: 0.6),
          ]),
        ),
      );

  final linhas = [
    ('Corrigida', corrigidas),
    ('Parcial', parciais),
    ('Pendente', pendentes),
    ('Não verificada', qtd('Não verificada')),
    ('Não avaliada', e.where((x) => x.situacao.isEmpty).length),
  ];
  final maior = [for (final (_, n) in linhas) n, 1].reduce((a, b) => a > b ? a : b);
  pw.Widget barra(String s, int n) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 7),
        child: pw.Row(children: [
          pw.SizedBox(width: 86, child: _t(s, tam: 9, negrito: true, cor: _marinho)),
          pw.Expanded(
            child: pw.Container(
              height: 12,
              decoration: pw.BoxDecoration(color: _fundoClaro, borderRadius: pw.BorderRadius.circular(6)),
              child: n == 0
                  ? null
                  : pw.Row(children: [
                      pw.Expanded(
                        flex: n,
                        child: pw.Container(
                          height: 12,
                          decoration: pw.BoxDecoration(color: _corSituacao(s), borderRadius: pw.BorderRadius.circular(6)),
                        ),
                      ),
                      if (maior > n) pw.Expanded(flex: maior - n, child: pw.SizedBox()),
                    ]),
            ),
          ),
          pw.SizedBox(width: 30, child: _t('$n', tam: 10, negrito: true, cor: _marinho, alinhar: pw.TextAlign.right)),
        ]),
      );

  return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
    pw.Container(
      height: 330,
      color: _marinho,
      padding: const pw.EdgeInsets.fromLTRB(44, 50, 44, 34),
      child: pw.Stack(children: [
        pw.Positioned(right: 0, bottom: 0, child: _predios()),
        pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Row(children: [
            pw.Container(width: 28, height: 3, color: _ambar),
            pw.SizedBox(width: 8),
            _t('RELATÓRIO TÉCNICO', tam: 9, negrito: true, cor: _ambar, espaco: 2),
          ]),
          pw.SizedBox(height: 14),
          _t('REINSPEÇÃO', tam: 34, negrito: true, cor: PdfColors.white, espaco: 1),
          _t('PREDIAL', tam: 34, negrito: true, cor: PdfColors.white, espaco: 1),
          pw.Spacer(),
          _t('IMÓVEL', tam: 8, negrito: true, cor: _ambar, espaco: 1.5),
          pw.SizedBox(height: 3),
          pw.SizedBox(width: 330, child: _t(obra.toUpperCase(), tam: 20, negrito: true, cor: PdfColors.white, maxLinhas: 2)),
          pw.SizedBox(height: 10),
          pw.SizedBox(width: 330, child: _t(nome, tam: 10, cor: _azulSuave, maxLinhas: 1)),
          pw.SizedBox(height: 4),
          if (ri != null) _t('Reinspeção realizada ${periodoTexto(ri, rf, longo: true)}', tam: 10, cor: _azulSuave),
          if (vi != null) _t('Vistoria original ${periodoTexto(vi, vf, longo: true)}', tam: 10, cor: _azulSuave),
        ]),
      ]),
    ),
    pw.Container(height: 5, color: _ambar),
    pw.Expanded(
      child: pw.Padding(
        padding: const pw.EdgeInsets.fromLTRB(44, 26, 44, 0),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
          _tituloSecao('', 'Resumo da reinspeção'),
          pw.SizedBox(height: 4),
          pw.Row(children: [
            numero('${e.length}', 'Patologias', _marinho),
            pw.SizedBox(width: 8),
            numero('$corrigidas', 'Corrigidas', _verde),
            pw.SizedBox(width: 8),
            numero('$parciais', 'Parciais', _ambar),
            pw.SizedBox(width: 8),
            numero('$pendentes', 'Pendentes', _vermelho),
          ]),
          pw.SizedBox(height: 16),
          pw.Container(
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: _cinzaLinha, width: 0.8),
              borderRadius: pw.BorderRadius.circular(10),
            ),
            child: pw.Row(children: [
              _t('$pct%', tam: 30, negrito: true, cor: _verde),
              pw.SizedBox(width: 12),
              pw.Expanded(
                child: _t(
                    avaliadas == 0
                        ? 'Nenhuma patologia avaliada ainda.'
                        : 'das $avaliadas patologias avaliadas foram corrigidas.',
                    tam: 10,
                    cor: _marinho),
              ),
            ]),
          ),
          pw.SizedBox(height: 16),
          _t('SITUAÇÃO DAS PATOLOGIAS', tam: 8, negrito: true, cor: _cinzaTexto, espaco: 0.8),
          pw.SizedBox(height: 10),
          for (final (s, n) in linhas) barra(s, n),
          pw.Spacer(),
          pw.Container(
            padding: const pw.EdgeInsets.all(14),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: _cinzaLinha, width: 0.8),
              borderRadius: pw.BorderRadius.circular(10),
            ),
            child: pw.Row(children: [
              pw.Container(
                width: 38,
                height: 38,
                decoration: pw.BoxDecoration(color: _marinho, shape: pw.BoxShape.circle),
                alignment: pw.Alignment.center,
                child: _t('FB', tam: 13, negrito: true, cor: _ambar),
              ),
              pw.SizedBox(width: 12),
              pw.Expanded(
                child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                  _t('RESPONSÁVEL TÉCNICO', tam: 7, negrito: true, cor: _cinzaTexto, espaco: 0.8),
                  pw.SizedBox(height: 2),
                  _t('Eng. Fernando Bacelar', tam: 12, negrito: true, cor: _marinho),
                  _t('$_crea  -  $_fone', tam: 9, cor: _cinzaTexto),
                ]),
              ),
            ]),
          ),
          pw.SizedBox(height: 14),
          _rodape(ctx),
          pw.SizedBox(height: 18),
        ]),
      ),
    ),
  ]);
}

pw.Widget _cabecalhoReinsp(String obra, String nome, String periodo) {
  pw.Widget info(String rotulo, String valor, {int flex = 1}) => pw.Expanded(
        flex: flex,
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          _t(rotulo, tam: 6, negrito: true, cor: _cinzaTexto, espaco: 0.8),
          pw.SizedBox(height: 1.5),
          _t(valor.toUpperCase(), tam: 8.5, negrito: true, cor: _marinho, maxLinhas: 1),
        ]),
      );
  return pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 12),
    child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: pw.BoxDecoration(
          color: _marinho,
          borderRadius: const pw.BorderRadius.only(topLeft: pw.Radius.circular(8), topRight: pw.Radius.circular(8)),
        ),
        child: pw.Row(children: [
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            _t('RELATÓRIO DE REINSPEÇÃO PREDIAL', tam: 11, negrito: true, cor: PdfColors.white, espaco: 0.8),
            _t('ENGENHEIRO $_engenheiro', tam: 7.5, negrito: true, cor: _ambar, espaco: 1),
          ]),
          pw.Spacer(),
          _t(_crea, tam: 7.5, cor: _azulSuave),
        ]),
      ),
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: pw.BoxDecoration(
          color: _fundoClaro,
          border: pw.Border(bottom: pw.BorderSide(color: _ambar, width: 2)),
        ),
        child: pw.Row(children: [
          info('IMÓVEL', obra, flex: 5),
          info('REINSPEÇÃO', nome, flex: 4),
          info('PERÍODO DA REINSPEÇÃO', periodo, flex: 3),
        ]),
      ),
    ]),
  );
}

pw.Widget _tabelaReinsp(List<EntradaReinsp> entradas) {
  const cab = [
    'ÁREA / AMBIENTE', 'DESCRIÇÃO DA PATOLOGIA', 'CRITICIDADE', 'PRAZO', 'DATA PROGRAMADA', 'RESPONSÁVEL',
    'SITUAÇÃO', 'OBSERVAÇÃO DA REINSPEÇÃO', 'FOTOS',
  ];
  pw.Widget cel(pw.Widget filho, {bool centro = false}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: centro ? pw.Center(child: filho) : filho,
      );
  final linhas = <pw.TableRow>[
    pw.TableRow(
      repeat: true,
      decoration: pw.BoxDecoration(color: _marinho),
      children: [
        for (final c in cab)
          cel(_t(c, tam: 5.6, negrito: true, cor: PdfColors.white, alinhar: pw.TextAlign.center), centro: true),
      ],
    ),
  ];
  var zebra = false;
  String? ultimoLocal;
  for (final e in entradas) {
    final local = '${e.area} > ${e.ambiente}';
    if (local != ultimoLocal) zebra = !zebra;
    final it = e.item;
    final antes = it.fotos.map((f) => f.rotulo).join(', ');
    final depois = e.fotosNovas.map((f) => f.rotulo).join(', ');
    linhas.add(pw.TableRow(decoration: pw.BoxDecoration(color: zebra ? PdfColors.white : _fundoClaro), children: [
      cel(local == ultimoLocal ? pw.SizedBox() : _t(local.toUpperCase(), tam: 6.4, negrito: true, cor: _marinho)),
      cel(_t(it.descricao, tam: 7)),
      cel(it.criticidade.isEmpty ? pw.SizedBox() : _pilula(it.criticidade, _corCrit(it.criticidade), tam: 6), centro: true),
      cel(_t(it.prazo, tam: 7, alinhar: pw.TextAlign.center), centro: true),
      cel(_t(it.dataProgramada == null ? '' : dataNumerica(it.dataProgramada!), tam: 7, alinhar: pw.TextAlign.center),
          centro: true),
      cel(_t(it.responsavel, tam: 7, alinhar: pw.TextAlign.center), centro: true),
      cel(_pilula(e.situacao.isEmpty ? 'Não avaliada' : e.situacao, _corSituacao(e.situacao), tam: 6), centro: true),
      cel(_t(e.observacao, tam: 7)),
      cel(
          _t(depois.isEmpty ? antes : '$antes\n> $depois',
              tam: 6.8, negrito: true, cor: _marinhoClaro, alinhar: pw.TextAlign.center),
          centro: true),
    ]));
    ultimoLocal = local;
  }
  if (linhas.length == 1) {
    linhas.add(pw.TableRow(children: [
      cel(_t('Nenhuma patologia na vistoria', tam: 7, italico: true)),
      for (var i = 0; i < 8; i++) cel(pw.SizedBox()),
    ]));
  }
  return pw.Table(
    border: pw.TableBorder(
      horizontalInside: pw.BorderSide(color: _cinzaLinha, width: 0.5),
      verticalInside: pw.BorderSide(color: _cinzaLinha, width: 0.5),
      bottom: pw.BorderSide(color: _marinho, width: 1),
      left: pw.BorderSide(color: _cinzaLinha, width: 0.5),
      right: pw.BorderSide(color: _cinzaLinha, width: 0.5),
    ),
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
    columnWidths: const {
      0: pw.FlexColumnWidth(1.7),
      1: pw.FlexColumnWidth(2.7),
      2: pw.FlexColumnWidth(1.0),
      3: pw.FlexColumnWidth(0.8),
      4: pw.FlexColumnWidth(0.95),
      5: pw.FlexColumnWidth(1.1),
      6: pw.FlexColumnWidth(1.15),
      7: pw.FlexColumnWidth(2.6),
      8: pw.FlexColumnWidth(0.8),
    },
    children: linhas,
  );
}

pw.Widget _fichaReinsp(EntradaReinsp e, _CacheImagens cache) {
  pw.Widget rotulo(String s) => _t(s, tam: 6, negrito: true, cor: _cinzaTexto, espaco: 0.8);

  pw.Widget lado(String titulo, Foto? f, PdfColor cor) {
    final img = f == null ? null : cache.obter(f);
    return pw.Expanded(
      child: pw.Container(
        color: _fundoFoto,
        padding: const pw.EdgeInsets.all(4),
        child: pw.Column(children: [
          pw.Expanded(
            child: f == null
                ? pw.Center(child: _t('SEM FOTO', tam: 8, negrito: true, cor: _cinzaTexto, espaco: 1))
                : (img == null
                    ? pw.Center(child: _t('Foto ${f.rotulo} não encontrada', tam: 7, cor: _cinzaTexto))
                    : pw.Center(child: pw.Image(img, fit: pw.BoxFit.contain))),
          ),
          pw.SizedBox(height: 3),
          _pilula(f == null ? titulo : '$titulo  -  FOTO ${f.rotulo}  -  ${dataNumerica(f.criadoEm)}', cor, tam: 6.2),
        ]),
      ),
    );
  }

  final it = e.item;
  return pw.Container(
    decoration: pw.BoxDecoration(
      color: PdfColors.white,
      borderRadius: pw.BorderRadius.circular(8),
      border: pw.Border.all(color: _cinzaLinha, width: 0.8),
    ),
    child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Expanded(
        child: pw.ClipRRect(
          horizontalRadius: 8,
          verticalRadius: 8,
          child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
            lado('ANTES', it.fotos.isEmpty ? null : it.fotos.first, _cinzaTexto),
            pw.SizedBox(width: 2),
            lado('DEPOIS', e.fotosNovas.isEmpty ? null : e.fotosNovas.first, _marinho),
          ]),
        ),
      ),
      pw.Container(
        color: _marinho,
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: pw.Row(children: [
          pw.Expanded(
            child: _t('${e.area} > ${e.ambiente}'.toUpperCase(), tam: 7.2, negrito: true, cor: PdfColors.white, maxLinhas: 1),
          ),
          if (it.criticidade.isNotEmpty) ...[
            _pilula(it.criticidade, _corCrit(it.criticidade), tam: 6),
            pw.SizedBox(width: 4),
          ],
          _pilula(e.situacao.isEmpty ? 'Não avaliada' : e.situacao, _corSituacao(e.situacao), tam: 6.2),
        ]),
      ),
      pw.SizedBox(
        height: 62,
        child: pw.Padding(
          padding: const pw.EdgeInsets.fromLTRB(8, 5, 8, 4),
          child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Expanded(
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                rotulo('PATOLOGIA REGISTRADA'),
                pw.SizedBox(height: 1.5),
                _t(it.descricao.isEmpty ? '-' : it.descricao, tam: 7.2, maxLinhas: 4),
              ]),
            ),
            pw.SizedBox(width: 10),
            pw.Expanded(
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                rotulo('OBSERVAÇÃO DA REINSPEÇÃO'),
                pw.SizedBox(height: 1.5),
                _t(e.observacao.isEmpty ? '-' : e.observacao, tam: 7.2, maxLinhas: 4, cor: _marinho),
              ]),
            ),
          ]),
        ),
      ),
    ]),
  );
}
