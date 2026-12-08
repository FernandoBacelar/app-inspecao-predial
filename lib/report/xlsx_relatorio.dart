import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'pdf_relatorio.dart' show RelArea, periodoFotos;

/// Lista de patologias em Excel (.xlsx), formatada para o cliente usar como
/// plano de manutenção. Só a lista: as fotos ficam no PDF.
///
/// O arquivo é montado à mão (é um zip de XMLs), sem pacote externo, para ter
/// filtros, títulos fixos e configuração de impressão.
Uint8List montarXlsx(String obra, List<RelArea> areas) {
  final linhas = StringBuffer();
  final mesclas = <String>[];
  var r = 0; // linha atual

  String cel(String col, int lin, String valor, int estilo) {
    final v = _xml(valor);
    if (v.isEmpty) return '<c r="$col$lin" s="$estilo"/>';
    return '<c r="$col$lin" s="$estilo" t="inlineStr"><is><t xml:space="preserve">$v</t></is></c>';
  }

  String numero(String col, int lin, int? valor, int estilo) =>
      valor == null ? '<c r="$col$lin" s="$estilo"/>' : '<c r="$col$lin" s="$estilo"><v>$valor</v></c>';

  void linha(List<String> celulas, {double? altura}) {
    r++;
    final ht = altura == null ? '' : ' ht="${altura.toStringAsFixed(1)}" customHeight="1"';
    linhas.write('<row r="$r"$ht>${celulas.join()}</row>');
  }

  // ---- cabeçalho
  final (ini, fim) = periodoFotos(areas.expand((a) => a.fotos));
  final periodo = ini == null
      ? '-'
      : (_data(ini) == _data(fim!) ? _data(ini) : '${_data(ini)} a ${_data(fim)}');

  linha([cel('A', 1, 'RELATÓRIO DE INSPEÇÃO PREDIAL  -  LISTA DE PATOLOGIAS', _sTitulo)], altura: 26);
  mesclas.add('A1:M1');
  linha([
    cel('A', 2, 'IMÓVEL', _sRotulo),
    cel('B', 2, obra, _sInfo),
    cel('G', 2, 'PERÍODO DA VISTORIA', _sRotulo),
    cel('H', 2, periodo, _sInfo),
    cel('J', 2, 'RESPONSÁVEL TÉCNICO', _sRotulo),
    cel('K', 2, 'Eng. Fernando Bacelar - CREA-CE 41.422 D', _sInfo),
  ], altura: 20);
  mesclas.addAll(['B2:F2', 'H2:I2', 'K2:M2']);
  linha([
    cel('A', 3, 'ÁREAS', _sRotulo),
    cel('B', 3, areas.map((a) => a.nome).join('  -  '), _sInfo),
  ], altura: 20);
  mesclas.add('B3:M3');

  const titulos = [
    'ÁREA', 'AMBIENTE', 'PISO', 'PAREDE', 'TETO', 'DESCRIÇÃO DA PATOLOGIA', 'RECOMENDAÇÃO TÉCNICA',
    'FOTOS', 'CRITICIDADE', 'PRAZO', 'DATA PROGRAMADA', 'RESPONSÁVEL', 'OBSERVAÇÕES',
  ];
  const cols = ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M'];
  const larguras = [16.0, 22.0, 6.5, 8.0, 6.5, 48.0, 48.0, 10.0, 12.0, 11.0, 13.0, 20.0, 36.0];
  linha([for (var i = 0; i < titulos.length; i++) cel(cols[i], 4, titulos[i], _sCabecalho)], altura: 30);
  final linhaTitulos = r;

  // ---- patologias
  for (final area in areas) {
    for (final amb in area.ambientes) {
      if (!amb.inspecionado) continue;
      if (amb.itens.isEmpty) {
        final l = r + 1;
        linha([
          cel('A', l, area.nome, _sTexto),
          cel('B', l, amb.nome, _sNegrito),
          cel('C', l, '', _sCentro),
          cel('D', l, '', _sCentro),
          cel('E', l, '', _sCentro),
          cel('F', l, 'Inspecionado - sem patologias aparentes', _sVerde),
          for (final c in ['G', 'H', 'I', 'J']) cel(c, l, '', _sCentro),
          numero('K', l, null, _sData),
          cel('L', l, '', _sTexto),
          cel('M', l, '', _sTexto),
        ], altura: _altura([area.nome], [larguras[0]]));
        continue;
      }
      for (final it in amb.itens) {
        final l = r + 1;
        final textos = [area.nome, amb.nome, it.descricao, it.recomendacao, it.responsavel, it.observacao];
        final largs = [larguras[0], larguras[1], larguras[5], larguras[6], larguras[11], larguras[12]];
        linha([
          cel('A', l, area.nome, _sTexto),
          cel('B', l, amb.nome, _sNegrito),
          cel('C', l, it.piso ? 'X' : '', _sCentro),
          cel('D', l, it.parede ? 'X' : '', _sCentro),
          cel('E', l, it.teto ? 'X' : '', _sCentro),
          cel('F', l, it.descricao, _sTexto),
          cel('G', l, it.recomendacao, _sTexto),
          cel('H', l, it.fotos.map((f) => '${f.numero}').join(', '), _sCentro),
          cel('I', l, it.criticidade, switch (it.criticidade) {
            'Mínima' => _sMinima,
            'Média' => _sMedia,
            'Crítica' => _sCritica,
            _ => _sCentro,
          }),
          cel('J', l, it.prazo, _sCentro),
          numero('K', l, it.dataProgramada == null ? null : _serial(it.dataProgramada!), _sData),
          cel('L', l, it.responsavel, _sTexto),
          cel('M', l, it.observacao, _sTexto),
        ], altura: _altura(textos, largs));
      }
    }
  }
  if (r == linhaTitulos) {
    linha([cel('A', r + 1, 'Nenhum ambiente inspecionado', _sTexto)]);
  }
  final ultima = r;

  final colunas = StringBuffer();
  for (var i = 0; i < larguras.length; i++) {
    colunas.write('<col min="${i + 1}" max="${i + 1}" width="${larguras[i]}" customWidth="1"/>');
  }

  final planilha = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<sheetPr><pageSetUpPr fitToPage="1"/></sheetPr>'
      '<dimension ref="A1:M$ultima"/>'
      '<sheetViews><sheetView workbookViewId="0" zoomScale="90" zoomScaleNormal="90">'
      '<pane ySplit="$linhaTitulos" topLeftCell="A${linhaTitulos + 1}" activePane="bottomLeft" state="frozen"/>'
      '<selection pane="bottomLeft" activeCell="A${linhaTitulos + 1}" sqref="A${linhaTitulos + 1}"/>'
      '</sheetView></sheetViews>'
      '<sheetFormatPr defaultRowHeight="15"/>'
      '<cols>$colunas</cols>'
      '<sheetData>$linhas</sheetData>'
      '<autoFilter ref="A$linhaTitulos:M$ultima"/>'
      '<mergeCells count="${mesclas.length}">${mesclas.map((m) => '<mergeCell ref="$m"/>').join()}</mergeCells>'
      '<printOptions horizontalCentered="1"/>'
      '<pageMargins left="0.4" right="0.4" top="0.5" bottom="0.6" header="0.3" footer="0.3"/>'
      '<pageSetup paperSize="9" orientation="landscape" fitToWidth="1" fitToHeight="0"/>'
      '<headerFooter><oddFooter>&amp;LEng. Fernando Bacelar - CREA-CE 41.422 D&amp;RPágina &amp;P de &amp;N</oddFooter></headerFooter>'
      '</worksheet>';

  final pasta = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<sheets><sheet name="Patologias" sheetId="1" r:id="rId1"/></sheets>'
      '<definedNames>'
      '<definedName name="_xlnm._FilterDatabase" localSheetId="0" hidden="1">Patologias!\$A\$$linhaTitulos:\$M\$$ultima</definedName>'
      '<definedName name="_xlnm.Print_Titles" localSheetId="0">Patologias!\$$linhaTitulos:\$$linhaTitulos</definedName>'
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
  List<int>? bytes = ZipEncoder().encode(zip);
  return Uint8List.fromList(bytes!);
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

const _estilos = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
    '<numFmts count="1"><numFmt numFmtId="164" formatCode="dd/mm/yyyy"/></numFmts>'
    '<fonts count="10">'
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
    '</fonts>'
    '<fills count="6">'
    '<fill><patternFill patternType="none"/></fill>'
    '<fill><patternFill patternType="gray125"/></fill>'
    '<fill><patternFill patternType="solid"><fgColor rgb="FF12355B"/><bgColor indexed="64"/></patternFill></fill>'
    '<fill><patternFill patternType="solid"><fgColor rgb="FFC6EFCE"/><bgColor indexed="64"/></patternFill></fill>'
    '<fill><patternFill patternType="solid"><fgColor rgb="FFFFEB9C"/><bgColor indexed="64"/></patternFill></fill>'
    '<fill><patternFill patternType="solid"><fgColor rgb="FFFFC7CE"/><bgColor indexed="64"/></patternFill></fill>'
    '</fills>'
    '<borders count="2">'
    '<border><left/><right/><top/><bottom/><diagonal/></border>'
    '<border><left style="thin"><color rgb="FFD5DCE5"/></left><right style="thin"><color rgb="FFD5DCE5"/></right>'
    '<top style="thin"><color rgb="FFD5DCE5"/></top><bottom style="thin"><color rgb="FFD5DCE5"/></bottom><diagonal/></border>'
    '</borders>'
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
    '<cellXfs count="13">'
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
    '</cellXfs>'
    '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
    '</styleSheet>';
