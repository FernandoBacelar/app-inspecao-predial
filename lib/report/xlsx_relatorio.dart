import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../db.dart' show EntradaReinsp;
import 'pdf_relatorio.dart' show RelArea, periodoFotos;

/// Planilhas Excel (.xlsx) formatadas para o cliente usar como plano de
/// manutenção: a lista da vistoria e a lista da reinspeção. Só as listas:
/// as fotos ficam no PDF.
///
/// O arquivo é montado à mão (é um zip de XMLs), sem pacote externo, para ter
/// filtros, títulos fixos e configuração de impressão.

class _Col {
  final String titulo;
  final double largura;
  /// Texto longo: entra no cálculo da altura da linha.
  final bool longo;
  const _Col(this.titulo, this.largura, {this.longo = false});
}

class _Cel {
  final String texto;
  final int? numero;
  final int estilo;
  const _Cel(this.texto, this.estilo) : numero = null;
  const _Cel.numero(this.numero, this.estilo) : texto = '';
}

const _letras = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';

Uint8List _planilha({
  required String titulo,
  required String nomeAba,
  required List<(String, String)> infos,
  required List<_Col> cols,
  required List<List<_Cel>> dados,
  String vazio = 'Nenhum registro',
}) {
  final linhas = StringBuffer();
  final mesclas = <String>[];
  final ultimaCol = _letras[cols.length - 1];
  var r = 0;

  String cel(String col, int lin, _Cel c) {
    if (c.numero != null) return '<c r="$col$lin" s="${c.estilo}"><v>${c.numero}</v></c>';
    final v = _xml(c.texto);
    if (v.isEmpty) return '<c r="$col$lin" s="${c.estilo}"/>';
    return '<c r="$col$lin" s="${c.estilo}" t="inlineStr"><is><t xml:space="preserve">$v</t></is></c>';
  }

  void linha(List<_Cel> celulas, {double? altura}) {
    r++;
    final ht = altura == null ? '' : ' ht="${altura.toStringAsFixed(1)}" customHeight="1"';
    linhas.write('<row r="$r"$ht>');
    for (var i = 0; i < celulas.length; i++) {
      linhas.write(cel(_letras[i], r, celulas[i]));
    }
    linhas.write('</row>');
  }

  linha([_Cel(titulo, _sTitulo)], altura: 26);
  mesclas.add('A1:${ultimaCol}1');
  for (final (rotulo, valor) in infos) {
    linha([_Cel(rotulo, _sRotulo), _Cel(valor, _sInfo)], altura: 18);
    mesclas.add('B$r:$ultimaCol$r');
  }
  linha([], altura: 6);
  linha([for (final c in cols) _Cel(c.titulo, _sCabecalho)], altura: 30);
  final linhaTitulos = r;

  for (final d in dados) {
    final textos = <String>[], largs = <double>[];
    for (var i = 0; i < cols.length && i < d.length; i++) {
      if (cols[i].longo) {
        textos.add(d[i].texto);
        largs.add(cols[i].largura);
      }
    }
    linha(d, altura: _altura(textos, largs));
  }
  if (r == linhaTitulos) linha([_Cel(vazio, _sTexto)]);
  final ultima = r;

  final colunas = StringBuffer();
  for (var i = 0; i < cols.length; i++) {
    colunas.write('<col min="${i + 1}" max="${i + 1}" width="${cols[i].largura}" customWidth="1"/>');
  }

  final planilha = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<sheetPr><pageSetUpPr fitToPage="1"/></sheetPr>'
      '<dimension ref="A1:$ultimaCol$ultima"/>'
      '<sheetViews><sheetView workbookViewId="0" zoomScale="90" zoomScaleNormal="90">'
      '<pane ySplit="$linhaTitulos" topLeftCell="A${linhaTitulos + 1}" activePane="bottomLeft" state="frozen"/>'
      '<selection pane="bottomLeft" activeCell="A${linhaTitulos + 1}" sqref="A${linhaTitulos + 1}"/>'
      '</sheetView></sheetViews>'
      '<sheetFormatPr defaultRowHeight="15"/>'
      '<cols>$colunas</cols>'
      '<sheetData>$linhas</sheetData>'
      '<autoFilter ref="A$linhaTitulos:$ultimaCol$ultima"/>'
      '<mergeCells count="${mesclas.length}">${mesclas.map((m) => '<mergeCell ref="$m"/>').join()}</mergeCells>'
      '<printOptions horizontalCentered="1"/>'
      '<pageMargins left="0.4" right="0.4" top="0.5" bottom="0.6" header="0.3" footer="0.3"/>'
      '<pageSetup paperSize="9" orientation="landscape" fitToWidth="1" fitToHeight="0"/>'
      '<headerFooter><oddFooter>&amp;LEng. Fernando Bacelar - CREA-CE 41.422 D&amp;RPágina &amp;P de &amp;N</oddFooter></headerFooter>'
      '</worksheet>';

  final pasta = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<sheets><sheet name="$nomeAba" sheetId="1" r:id="rId1"/></sheets>'
      '<definedNames>'
      '<definedName name="_xlnm._FilterDatabase" localSheetId="0" hidden="1">\'$nomeAba\'!\$A\$$linhaTitulos:\$$ultimaCol\$$ultima</definedName>'
      '<definedName name="_xlnm.Print_Titles" localSheetId="0">\'$nomeAba\'!\$$linhaTitulos:\$$linhaTitulos</definedName>'
      '</definedNames>'
      '</workbook>';

  final arquivos = <String, String>{
    '[Content_Types].xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '</Types>',
    '_rels/.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>',
    'xl/_rels/workbook.xml.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
        '</Relationships>',
    'xl/workbook.xml': pasta,
    'xl/worksheets/sheet1.xml': planilha,
    'xl/styles.xml': _estilos,
  };

  final zip = Archive();
  arquivos.forEach((nome, conteudo) {
    final b = utf8.encode(conteudo);
    zip.addFile(ArchiveFile(nome, b.length, b));
  });
  final List<int>? bytes = ZipEncoder().encode(zip);
  return Uint8List.fromList(bytes ?? const []);
}

String _periodo(Iterable<DateTime?> datas) {
  DateTime? a, b;
  for (final d in datas) {
    if (d == null) continue;
    if (a == null || d.isBefore(a)) a = d;
    if (b == null || d.isAfter(b)) b = d;
  }
  if (a == null) return '-';
  return _data(a) == _data(b!) ? _data(a) : '${_data(a)} a ${_data(b)}';
}

int _estiloCrit(String c) => switch (c) {
      'Mínima' => _sMinima,
      'Média' => _sMedia,
      'Crítica' => _sCritica,
      _ => _sCentro,
    };

const _respTecnico = 'Eng. Fernando Bacelar - CREA-CE 41.422 D';

// ------------------------------------------------------------------ vistoria

/// Lista de patologias da vistoria.
Uint8List montarXlsx(String obra, List<RelArea> areas) {
  final (ini, fim) = periodoFotos(areas.expand((a) => a.fotos));
  final dados = <List<_Cel>>[];
  for (final area in areas) {
    for (final amb in area.ambientes) {
      if (!amb.inspecionado) continue;
      if (amb.itens.isEmpty) {
        dados.add([
          _Cel(area.nome, _sTexto),
          _Cel(amb.nome, _sNegrito),
          const _Cel('', _sCentro),
          const _Cel('', _sCentro),
          const _Cel('', _sCentro),
          const _Cel('Inspecionado - sem patologias aparentes', _sVerde),
          for (var i = 0; i < 4; i++) const _Cel('', _sCentro),
          const _Cel.numero(null, _sData),
          const _Cel('', _sTexto),
          const _Cel('', _sTexto),
        ]);
        continue;
      }
      for (final it in amb.itens) {
        dados.add([
          _Cel(area.nome, _sTexto),
          _Cel(amb.nome, _sNegrito),
          _Cel(it.piso ? 'X' : '', _sCentro),
          _Cel(it.parede ? 'X' : '', _sCentro),
          _Cel(it.teto ? 'X' : '', _sCentro),
          _Cel(it.descricao, _sTexto),
          _Cel(it.recomendacao, _sTexto),
          _Cel(it.fotos.map((f) => '${f.numero}').join(', '), _sCentro),
          _Cel(it.criticidade, _estiloCrit(it.criticidade)),
          _Cel(it.prazo, _sCentro),
          _Cel.numero(it.dataProgramada == null ? null : _serial(it.dataProgramada!), _sData),
          _Cel(it.responsavel, _sTexto),
          _Cel(it.observacao, _sTexto),
        ]);
      }
    }
  }
  return _planilha(
    titulo: 'RELATÓRIO DE INSPEÇÃO PREDIAL  -  LISTA DE PATOLOGIAS',
    nomeAba: 'Patologias',
    infos: [
      ('IMÓVEL', obra),
      ('ÁREAS', areas.map((a) => a.nome).join('  -  ')),
      ('PERÍODO DA VISTORIA', ini == null ? '-' : _periodo([ini, fim])),
      ('RESPONSÁVEL TÉCNICO', _respTecnico),
    ],
    cols: const [
      _Col('ÁREA', 16, longo: true),
      _Col('AMBIENTE', 22, longo: true),
      _Col('PISO', 6.5),
      _Col('PAREDE', 8),
      _Col('TETO', 6.5),
      _Col('DESCRIÇÃO DA PATOLOGIA', 48, longo: true),
      _Col('RECOMENDAÇÃO TÉCNICA', 48, longo: true),
      _Col('FOTOS', 10),
      _Col('CRITICIDADE', 12),
      _Col('PRAZO', 11),
      _Col('DATA PROGRAMADA', 13),
      _Col('RESPONSÁVEL', 20, longo: true),
      _Col('OBSERVAÇÕES', 36, longo: true),
    ],
    dados: dados,
    vazio: 'Nenhum ambiente inspecionado',
  );
}

// ------------------------------------------------------------------ reinspeção

/// Lista da reinspeção: situação de cada patologia da vistoria.
Uint8List montarXlsxReinspecao(String obra, String nome, List<EntradaReinsp> entradas) {
  int estiloSit(String s) => switch (s) {
        'Corrigida' => _sMinima,
        'Parcial' => _sMedia,
        'Pendente' => _sCritica,
        _ => _sCinza,
      };
  int qtd(String s) => entradas.where((e) => e.situacao == s).length;
  final dados = [
    for (final e in entradas)
      [
        _Cel(e.area, _sTexto),
        _Cel(e.ambiente, _sNegrito),
        _Cel(e.item.descricao, _sTexto),
        _Cel(e.item.criticidade, _estiloCrit(e.item.criticidade)),
        _Cel(e.item.prazo, _sCentro),
        _Cel.numero(e.item.dataProgramada == null ? null : _serial(e.item.dataProgramada!), _sData),
        _Cel(e.item.responsavel, _sTexto),
        _Cel(e.situacao.isEmpty ? 'Não avaliada' : e.situacao, estiloSit(e.situacao)),
        _Cel(e.observacao, _sTexto),
        _Cel(e.item.fotos.map((f) => f.rotulo).join(', '), _sCentro),
        _Cel(e.fotosNovas.map((f) => f.rotulo).join(', '), _sCentro),
      ],
  ];
  return _planilha(
    titulo: 'RELATÓRIO DE REINSPEÇÃO PREDIAL  -  SITUAÇÃO DAS PATOLOGIAS',
    nomeAba: 'Reinspeção',
    infos: [
      ('IMÓVEL', obra),
      ('REINSPEÇÃO', nome),
      ('PERÍODO DA REINSPEÇÃO', _periodo(entradas.expand((e) => e.fotosNovas).map((f) => f.criadoEm))),
      ('VISTORIA ORIGINAL', _periodo(entradas.expand((e) => e.item.fotos).map((f) => f.criadoEm))),
      (
        'RESUMO',
        '${entradas.length} patologias: ${qtd('Corrigida')} corrigida(s), ${qtd('Parcial')} parcial(is), '
            '${qtd('Pendente')} pendente(s), ${qtd('Não verificada')} não verificada(s)'
      ),
      ('RESPONSÁVEL TÉCNICO', _respTecnico),
    ],
    cols: const [
      _Col('ÁREA', 16, longo: true),
      _Col('AMBIENTE', 22, longo: true),
      _Col('DESCRIÇÃO DA PATOLOGIA', 48, longo: true),
      _Col('CRITICIDADE', 12),
      _Col('PRAZO', 11),
      _Col('DATA PROGRAMADA', 13),
      _Col('RESPONSÁVEL', 20, longo: true),
      _Col('SITUAÇÃO', 14),
      _Col('OBSERVAÇÃO DA REINSPEÇÃO', 44, longo: true),
      _Col('FOTOS ANTES', 11),
      _Col('FOTOS DEPOIS', 11),
    ],
    dados: dados,
    vazio: 'Nenhuma patologia na vistoria',
  );
}

// ------------------------------------------------------------------ apoio

String _data(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Data no formato do Excel (dias desde 30/12/1899).
int _serial(DateTime d) => DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(1899, 12, 30)).inDays;

/// Altura estimada da linha (o Excel não ajusta sozinho ao abrir).
double _altura(List<String> textos, List<double> larguras) {
  var maxLinhas = 1;
  for (var i = 0; i < textos.length; i++) {
    final porLinha = (larguras[i] * 1.15).floor().clamp(4, 400);
    var n = 0;
    for (final parte in textos[i].split('\n')) {
      n += (parte.length / porLinha).ceil().clamp(1, 1000);
    }
    if (n > maxLinhas) maxLinhas = n;
  }
  return (maxLinhas * 13.5 + 4).clamp(18, 400).toDouble();
}

String _xml(String s) {
  final b = StringBuffer();
  for (final c in s.runes) {
    if (c == 0x26) {
      b.write('&amp;');
    } else if (c == 0x3C) {
      b.write('&lt;');
    } else if (c == 0x3E) {
      b.write('&gt;');
    } else if (c == 0x22) {
      b.write('&quot;');
    } else if (c < 0x20 && c != 0x0A && c != 0x09) {
      // caracteres de controle não são aceitos no XML
    } else {
      b.writeCharCode(c);
    }
  }
  return b.toString();
}

// Índices dos estilos (cellXfs) definidos em _estilos
const _sTitulo = 1;
const _sRotulo = 2;
const _sInfo = 3;
const _sCabecalho = 4;
const _sTexto = 5;
const _sCentro = 6;
const _sData = 7;
const _sMinima = 8;
const _sMedia = 9;
const _sCritica = 10;
const _sNegrito = 11;
const _sVerde = 12;
const _sCinza = 13;

const _estilos = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
    '<numFmts count="1"><numFmt numFmtId="164" formatCode="dd/mm/yyyy"/></numFmts>'
    '<fonts count="11">'
    '<font><sz val="10"/><name val="Calibri"/><family val="2"/></font>'
    '<font><b/><sz val="14"/><color rgb="FFFFFFFF"/><name val="Calibri"/><family val="2"/></font>'
    '<font><b/><sz val="9"/><color rgb="FF5B6675"/><name val="Calibri"/><family val="2"/></font>'
    '<font><b/><sz val="11"/><color rgb="FF12355B"/><name val="Calibri"/><family val="2"/></font>'
    '<font><b/><sz val="10"/><color rgb="FFFFFFFF"/><name val="Calibri"/><family val="2"/></font>'
    '<font><b/><sz val="10"/><color rgb="FF006100"/><name val="Calibri"/><family val="2"/></font>'
    '<font><b/><sz val="10"/><color rgb="FF9C5700"/><name val="Calibri"/><family val="2"/></font>'
    '<font><b/><sz val="10"/><color rgb="FF9C0006"/><name val="Calibri"/><family val="2"/></font>'
    '<font><b/><sz val="10"/><color rgb="FF12355B"/><name val="Calibri"/><family val="2"/></font>'
    '<font><i/><sz val="10"/><color rgb="FF2E9D5B"/><name val="Calibri"/><family val="2"/></font>'
    '<font><b/><sz val="10"/><color rgb="FF5B6675"/><name val="Calibri"/><family val="2"/></font>'
    '</fonts>'
    '<fills count="7">'
    '<fill><patternFill patternType="none"/></fill>'
    '<fill><patternFill patternType="gray125"/></fill>'
    '<fill><patternFill patternType="solid"><fgColor rgb="FF12355B"/><bgColor indexed="64"/></patternFill></fill>'
    '<fill><patternFill patternType="solid"><fgColor rgb="FFC6EFCE"/><bgColor indexed="64"/></patternFill></fill>'
    '<fill><patternFill patternType="solid"><fgColor rgb="FFFFEB9C"/><bgColor indexed="64"/></patternFill></fill>'
    '<fill><patternFill patternType="solid"><fgColor rgb="FFFFC7CE"/><bgColor indexed="64"/></patternFill></fill>'
    '<fill><patternFill patternType="solid"><fgColor rgb="FFE6EBF1"/><bgColor indexed="64"/></patternFill></fill>'
    '</fills>'
    '<borders count="2">'
    '<border><left/><right/><top/><bottom/><diagonal/></border>'
    '<border><left style="thin"><color rgb="FFD5DCE5"/></left><right style="thin"><color rgb="FFD5DCE5"/></right>'
    '<top style="thin"><color rgb="FFD5DCE5"/></top><bottom style="thin"><color rgb="FFD5DCE5"/></bottom><diagonal/></border>'
    '</borders>'
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
    '<cellXfs count="14">'
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
    '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1">'
    '<alignment horizontal="left" vertical="center" indent="1"/></xf>'
    '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1" applyAlignment="1">'
    '<alignment vertical="center"/></xf>'
    '<xf numFmtId="0" fontId="3" fillId="0" borderId="0" xfId="0" applyFont="1" applyAlignment="1">'
    '<alignment vertical="center"/></xf>'
    '<xf numFmtId="0" fontId="4" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1">'
    '<alignment horizontal="center" vertical="center" wrapText="1"/></xf>'
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1">'
    '<alignment vertical="top" wrapText="1"/></xf>'
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1">'
    '<alignment horizontal="center" vertical="top" wrapText="1"/></xf>'
    '<xf numFmtId="164" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1" applyAlignment="1">'
    '<alignment horizontal="center" vertical="top"/></xf>'
    '<xf numFmtId="0" fontId="5" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1">'
    '<alignment horizontal="center" vertical="top"/></xf>'
    '<xf numFmtId="0" fontId="6" fillId="4" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1">'
    '<alignment horizontal="center" vertical="top"/></xf>'
    '<xf numFmtId="0" fontId="7" fillId="5" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1">'
    '<alignment horizontal="center" vertical="top"/></xf>'
    '<xf numFmtId="0" fontId="8" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1">'
    '<alignment vertical="top" wrapText="1"/></xf>'
    '<xf numFmtId="0" fontId="9" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1">'
    '<alignment vertical="top" wrapText="1"/></xf>'
    '<xf numFmtId="0" fontId="10" fillId="6" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1">'
    '<alignment horizontal="center" vertical="top"/></xf>'
    '</cellXfs>'
    '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
    '</styleSheet>';
