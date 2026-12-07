import 'dart:io';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../db.dart';
import '../widgets/comum.dart' show dataCurta;
import 'texto_pdf.dart';

/// Dados de uma área para o relatório (objetos simples, podem ir para outro isolate).
class RelAmbiente {
  final String nome;
  final bool semPatologias;
  final List<Item> itens;
  RelAmbiente(this.nome, this.semPatologias, this.itens);
}

class RelArea {
  final String nome;
  final DateTime data;
  final List<RelAmbiente> ambientes;
  RelArea(this.nome, this.data, this.ambientes);

  bool get comPontos => ambientes.any((a) => a.itens.isNotEmpty);
}

const _rodape = 'FERNANDO BACELAR - CREA-CE 41.422 D - 98211.4587';
final _cinza = PdfColor.fromInt(0xFFD9D9D9);
final _cinzaClaro = PdfColor.fromInt(0xFFF2F2F2);
final _borda = pw.Border.all(width: 0.6, color: PdfColors.black);

pw.TextStyle _st(double tam, {bool negrito = false}) =>
    pw.TextStyle(fontSize: tam, fontWeight: negrito ? pw.FontWeight.bold : pw.FontWeight.normal);

pw.Widget _t(String s, {double tam = 7, bool negrito = false, pw.TextAlign? alinhar, int? maxLinhas}) =>
    pw.Text(textoPdf(s), style: _st(tam, negrito: negrito), textAlign: alinhar, maxLines: maxLinhas);

/// Monta o PDF completo. Roda fora da interface (Isolate.run).
Future<Uint8List> montarPdf(String obra, List<RelArea> areas) async {
  final doc = pw.Document(title: 'Relatório de Inspeção Predial - $obra', author: 'Eng. Fernando Bacelar');
  const margem = pw.EdgeInsets.fromLTRB(28, 24, 28, 20);

  for (final area in areas) {
    pw.Widget cab(pw.Context ctx) => _cabecalho(obra, area);

    // ---------- Parte 1: tabela resumo
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: margem,
      header: cab,
      footer: _rodapeW,
      build: (ctx) => [
        _tabela(area),
        pw.SizedBox(height: 14),
        _parecer(area.comPontos),
        pw.SizedBox(height: 40),
        _assinaturas(),
      ],
    ));

    // ---------- Parte 2: relatório fotográfico (2 fichas por página)
    final fichas = <pw.Widget>[];
    for (final amb in area.ambientes) {
      for (final it in amb.itens) {
        // Até 2 fotos por ficha; se houver mais, a patologia continua em outra ficha.
        final grupos = <List<Foto>>[];
        for (var i = 0; i < it.fotos.length; i += 2) {
          grupos.add(it.fotos.sublist(i, i + 2 > it.fotos.length ? it.fotos.length : i + 2));
        }
        if (grupos.isEmpty) grupos.add(const []);
        for (final g in grupos) {
          fichas.add(_ficha(area, amb, it, g));
        }
      }
    }
    for (var i = 0; i < fichas.length; i += 2) {
      final par = fichas.sublist(i, i + 2 > fichas.length ? fichas.length : i + 2);
      doc.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: margem,
        build: (ctx) => pw.Column(children: [
          cab(ctx),
          pw.Expanded(child: par[0]),
          pw.SizedBox(height: 10),
          pw.Expanded(child: par.length > 1 ? par[1] : pw.SizedBox()),
          _rodapeW(ctx),
        ]),
      ));
    }
  }
  return doc.save();
}

pw.Widget _cabecalho(String obra, RelArea area) => pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 8),
      child: pw.Column(children: [
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.all(4),
          decoration: pw.BoxDecoration(color: _cinza, border: _borda),
          child: pw.Column(children: [
            _t('RELATÓRIO DE INSPEÇÃO PREDIAL', tam: 12, negrito: true),
            _t('ENGENHEIRO FERNANDO BACELAR', tam: 9, negrito: true),
          ]),
        ),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          decoration: pw.BoxDecoration(border: _borda),
          child: pw.Row(children: [
            pw.Expanded(flex: 5, child: _rot('CONDOMÍNIO: ', obra.toUpperCase())),
            pw.Expanded(flex: 4, child: _rot('ÁREA VISTORIADA: ', area.nome.toUpperCase())),
            pw.Expanded(flex: 2, child: _rot('DATA: ', dataCurta(area.data))),
          ]),
        ),
      ]),
    );

pw.Widget _rot(String rotulo, String valor) => pw.RichText(
      text: pw.TextSpan(children: [
        pw.TextSpan(text: textoPdf(rotulo), style: _st(8, negrito: true)),
        pw.TextSpan(text: textoPdf(valor), style: _st(8)),
      ]),
    );

pw.Widget _rodapeW(pw.Context ctx) => pw.Container(
      margin: const pw.EdgeInsets.only(top: 6),
      padding: const pw.EdgeInsets.only(top: 3),
      decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(width: 0.6))),
      child: pw.Row(children: [
        pw.Expanded(child: _t(_rodape, tam: 7.5, negrito: true)),
        _t('Página ${ctx.pageNumber} de ${ctx.pagesCount}', tam: 7.5),
      ]),
    );

// ------------------------------------------------------------------ tabela

pw.Widget _cel(String s, {bool negrito = false, bool centro = false, PdfColor? fundo}) => pw.Container(
      color: fundo,
      padding: const pw.EdgeInsets.symmetric(horizontal: 2.5, vertical: 2.5),
      alignment: centro ? pw.Alignment.center : pw.Alignment.centerLeft,
      child: _t(s, tam: 6.8, negrito: negrito, alinhar: centro ? pw.TextAlign.center : pw.TextAlign.left),
    );

pw.Widget _tabela(RelArea area) {
  final cab = [
    'AMBIENTES VISTORIADOS', 'PISO', 'PAREDE', 'TETO', 'DESCRIÇÃO DA PATOLOGIA',
    'RECOMENDAÇÕES TÉCNICAS', 'FOTO', 'CRITICIDADE', 'PRAZO',
  ];
  final linhas = <pw.TableRow>[
    pw.TableRow(
      decoration: pw.BoxDecoration(color: _cinza),
      repeat: true,
      children: [for (final c in cab) _cel(c, negrito: true, centro: true)],
    ),
  ];
  for (final amb in area.ambientes) {
    if (amb.itens.isEmpty) {
      if (!amb.semPatologias) continue; // não inspecionado: fica fora
      linhas.add(pw.TableRow(children: [
        _cel(amb.nome.toUpperCase(), negrito: true, fundo: _cinzaClaro),
        _cel(''), _cel(''), _cel(''),
        _cel('Inspecionado - sem patologias aparentes'),
        _cel('-', centro: true), _cel('-', centro: true), _cel('-', centro: true), _cel('-', centro: true),
      ]));
      continue;
    }
    var primeira = true;
    for (final it in amb.itens) {
      linhas.add(pw.TableRow(children: [
        _cel(primeira ? amb.nome.toUpperCase() : '', negrito: true, fundo: _cinzaClaro),
        _cel(it.piso ? 'X' : '', centro: true, negrito: true),
        _cel(it.parede ? 'X' : '', centro: true, negrito: true),
        _cel(it.teto ? 'X' : '', centro: true, negrito: true),
        _cel(it.descricao),
        _cel(it.recomendacao),
        _cel(it.fotos.map((f) => '${f.numero}').join(', '), centro: true),
        _cel(it.criticidade, centro: true),
        _cel(it.prazo, centro: true),
      ]));
      primeira = false;
    }
  }
  if (linhas.length == 1) {
    linhas.add(pw.TableRow(children: [
      _cel('Nenhum ambiente inspecionado'),
      for (var i = 0; i < 8; i++) _cel(''),
    ]));
  }
  return pw.Table(
    border: pw.TableBorder.all(width: 0.5),
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
    columnWidths: const {
      0: pw.FlexColumnWidth(1.5),
      1: pw.FlexColumnWidth(0.5),
      2: pw.FlexColumnWidth(0.62),
      3: pw.FlexColumnWidth(0.5),
      4: pw.FlexColumnWidth(2.7),
      5: pw.FlexColumnWidth(2.9),
      6: pw.FlexColumnWidth(0.8),
      7: pw.FlexColumnWidth(0.95),
      8: pw.FlexColumnWidth(0.8),
    },
    children: linhas,
  );
}

pw.Widget _caixa(bool marcada) => pw.Container(
      width: 10,
      height: 10,
      margin: const pw.EdgeInsets.only(left: 14, right: 4),
      alignment: pw.Alignment.center,
      decoration: pw.BoxDecoration(border: _borda),
      child: marcada ? _t('X', tam: 8, negrito: true) : null,
    );

pw.Widget _parecer(bool comPontos) => pw.Container(
      padding: const pw.EdgeInsets.all(6),
      decoration: pw.BoxDecoration(border: _borda),
      child: pw.Row(children: [
        _t('PARECER DA VISTORIA:', tam: 9, negrito: true),
        _caixa(comPontos),
        _t('COM PONTOS A CORRIGIR', tam: 9),
        _caixa(!comPontos),
        _t('SEM PONTOS A CORRIGIR', tam: 9),
      ]),
    );

pw.Widget _assinaturas() {
  pw.Widget campo(String s) => pw.Expanded(
        child: pw.Column(children: [
          pw.Container(
            margin: const pw.EdgeInsets.symmetric(horizontal: 20),
            decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(width: 0.6))),
          ),
          pw.SizedBox(height: 3),
          _t(s, tam: 8, negrito: true),
        ]),
      );
  return pw.Row(children: [campo('ASSINATURA CLIENTE'), campo('ASSINATURA RESPONSÁVEL')]);
}

// ------------------------------------------------------------------ fichas

pw.Widget _rotuloCel(String s) => pw.Container(
      color: _cinza,
      padding: const pw.EdgeInsets.all(3),
      alignment: pw.Alignment.centerLeft,
      child: _t(s, tam: 7.5, negrito: true),
    );

pw.Widget _valorCel(String s, int maxLinhas) => pw.Padding(
      padding: const pw.EdgeInsets.all(3),
      child: _t(s, tam: 8, maxLinhas: maxLinhas),
    );

/// Uma linha da ficha: pares rótulo (cinza) + valor, lado a lado.
/// Usa Table, que calcula a altura da linha pelo conteúdo.
pw.Widget _linha(List<(String, String)> pares, {int maxLinhas = 1}) {
  final larguras = <int, pw.TableColumnWidth>{};
  for (var i = 0; i < pares.length; i++) {
    larguras[i * 2] = const pw.FixedColumnWidth(92);
    larguras[i * 2 + 1] = const pw.FlexColumnWidth(1);
  }
  return pw.Table(
    border: pw.TableBorder.all(width: 0.6),
    columnWidths: larguras,
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.full,
    children: [
      pw.TableRow(children: [
        for (final (r, v) in pares) ...[_rotuloCel(r), _valorCel(v, maxLinhas)],
      ]),
    ],
  );
}

pw.Widget _ficha(RelArea area, RelAmbiente amb, Item it, List<Foto> fotos) {
  final imgs = <pw.Widget>[];
  for (final f in fotos) {
    pw.Widget w;
    try {
      w = pw.Image(pw.MemoryImage(File(f.caminho).readAsBytesSync()), fit: pw.BoxFit.contain);
    } catch (_) {
      w = pw.Center(child: _t('Foto ${f.numero} não encontrada', tam: 8));
    }
    imgs.add(pw.Expanded(child: pw.Padding(padding: const pw.EdgeInsets.all(4), child: w)));
  }
  final arquivos = fotos.isEmpty ? '-' : fotos.map((f) => '${f.numero}').join(', ');
  final data = fotos.isNotEmpty ? fotos.first.criadoEm : area.data;

  return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
    _linha([('LOCAL', '${area.nome} - ${amb.nome}'.toUpperCase())]),
    _linha([('ARQUIVO', arquivos), ('DATA', dataCurta(data))]),
    pw.Expanded(
      child: pw.Container(
        decoration: pw.BoxDecoration(border: _borda),
        child: imgs.isEmpty
            ? pw.Center(child: _t('(sem foto)', tam: 8))
            : pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: imgs),
      ),
    ),
    _linha([('DESCRIÇÃO', it.descricao)], maxLinhas: 4),
    _linha([('RECOMENDAÇÕES TÉCNICAS', it.recomendacao)], maxLinhas: 4),
    _linha([('CRITICIDADE', it.criticidade.toUpperCase()), ('PRAZO', it.prazo)]),
  ]);
}
