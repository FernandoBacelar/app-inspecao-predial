import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../db.dart';
import '../ia/gemini.dart';
import '../screens/revisao_ia.dart';
import 'pdf_relatorio.dart';
import 'xlsx_relatorio.dart';

Future<Uint8List> _emSegundoPlano(String obra, List<RelArea> areas) =>
    Isolate.run(() => montarPdf(obra, areas));

/// Junta os dados dos ambientes escolhidos ([selecao]: área -> ambientes),
/// avisa sobre itens incompletos e gera o PDF e/ou o Excel.
Future<void> gerarRelatorio(BuildContext context,
    {required int obraId,
    required Map<int, Set<int>> selecao,
    String rotulo = 'Completo',
    bool pdf = true,
    bool excel = false,
    bool oferecerIA = true}) async {
  await Gemini.i.carregar();
  final comIA = oferecerIA && Gemini.i.configurado;
  final obra = await Db.i.obra(obraId);
  final dados = <RelArea>[];
  final pendencias = <String>[];

  for (final id in selecao.keys) {
    final area = await Db.i.area(id);
    final ambs = <RelAmbiente>[];
    for (final a in await Db.i.ambientes(id)) {
      if (!selecao[id]!.contains(a.id)) continue;
      final itens = await Db.i.itens(a.id);
      if (itens.isEmpty && !a.semPatologias) {
        pendencias.add('${area.nome} › ${a.nome}: não inspecionado (fica fora do relatório)');
      }
      for (final it in itens) {
        if (it.incompleto) {
          final d = it.descricao.isEmpty ? '(sem descrição)' : it.descricao;
          pendencias.add('${area.nome} › ${a.nome}: "${d.length > 50 ? '${d.substring(0, 50)}…' : d}" '
              '— falta ${it.faltando.join(', ')}');
        }
      }
      ambs.add(RelAmbiente(a.nome, a.semPatologias, itens));
    }
    dados.add(RelArea(area.nome, ambs, parecerTexto: area.parecer));
  }

  if (!context.mounted) return;
  if (pendencias.isNotEmpty) {
    final seguir = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 36),
        title: Text('${pendencias.length} pendência(s)'),
        content: SizedBox(
          width: 520,
          child: ListView(
            shrinkWrap: true,
            children: [for (final s in pendencias) ListTile(dense: true, leading: const Icon(Icons.circle, size: 8), title: Text(s))],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 'voltar'), child: const Text('Voltar e completar')),
          if (comIA)
            FilledButton.tonalIcon(
              onPressed: () => Navigator.pop(ctx, 'ia'),
              icon: const Icon(Icons.auto_awesome_rounded),
              label: const Text('Completar com IA'),
            ),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'gerar'), child: const Text('Gerar assim mesmo')),
        ],
      ),
    );
    if (!context.mounted) return;
    if (seguir == 'ia') {
      await Navigator.push(
          context, MaterialPageRoute(builder: (_) => RevisaoIAScreen(
              obraId: obraId,
              areaIds: selecao.keys.toList(),
              relatorio: (selecao: selecao, rotulo: rotulo, pdf: pdf, excel: excel))));
      return;
    }
    if (seguir != 'gerar') return;
  }

  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      content: Row(children: [CircularProgressIndicator(), SizedBox(width: 20), Text('Gerando relatório…')]),
    ),
  );
  Uint8List? bytesPdf;
  String? caminhoXlsx;
  final nomeBase = _nomeArquivo(obra.nome, rotulo);
  try {
    final pasta = Directory(p.join(Db.i.base.path, 'relatorios'));
    await pasta.create(recursive: true);
    if (excel) {
      final nomeObra = obra.nome;
      final b = await Isolate.run(() => montarXlsx(nomeObra, dados));
      caminhoXlsx = p.join(pasta.path, '$nomeBase.xlsx');
      await File(caminhoXlsx).writeAsBytes(b);
    }
    if (pdf) {
      final b = await _emSegundoPlano(obra.nome, dados);
      bytesPdf = b;
      try {
        await File(p.join(pasta.path, '$nomeBase.pdf')).writeAsBytes(b); // cópia guardada
      } catch (_) {}
    }
  } catch (e) {
    if (context.mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro ao gerar o relatório: $e')));
    }
    return;
  }
  if (!context.mounted) return;
  Navigator.pop(context);

  final b = bytesPdf;
  if (b != null) {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PdfTela(bytes: b, nomeArquivo: '$nomeBase.pdf', caminhoXlsx: caminhoXlsx)),
    );
  } else if (caminhoXlsx != null) {
    await abrirXlsx(context, caminhoXlsx);
  }
}

/// No notebook abre no Excel; no celular, abre o compartilhar.
Future<void> abrirXlsx(BuildContext context, String caminho) async {
  try {
    if (Platform.isWindows) {
      if (!await launchUrl(Uri.file(caminho))) throw Exception('não abriu');
    } else {
      await Share.shareXFiles([
        XFile(caminho, mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'),
      ]);
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Excel salvo em $caminho')));
    }
  }
}

/// Pergunta o formato (PDF e/ou Excel) e gera o relatório da reinspeção.
Future<void> pedirRelatorioReinspecao(BuildContext context, int reinspId) async {
  var pdf = true, excel = false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        icon: const Icon(Icons.fact_check_outlined, size: 32),
        title: const Text('Relatório da reinspeção'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          CheckboxListTile(
            value: pdf,
            onChanged: (v) => set(() => pdf = v ?? false),
            title: const Text('PDF'),
            subtitle: const Text('Resumo, lista e fotos de antes e depois'),
            secondary: const Icon(Icons.picture_as_pdf_outlined),
          ),
          CheckboxListTile(
            value: excel,
            onChanged: (v) => set(() => excel = v ?? false),
            title: const Text('Excel'),
            subtitle: const Text('Só a lista, com a situação de cada patologia'),
            secondary: const Icon(Icons.table_chart_outlined),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: pdf || excel ? () => Navigator.pop(ctx, true) : null, child: const Text('Gerar')),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return;

  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      content: Row(children: [CircularProgressIndicator(), SizedBox(width: 20), Text('Gerando relatório…')]),
    ),
  );
  Uint8List? bytesPdf;
  String? caminhoXlsx;
  var nomeBase = '';
  try {
    final r = await Db.i.reinspecao(reinspId);
    final obra = (await Db.i.obra(r.obraId)).nome;
    final entradas = await Db.i.entradasReinspecao(reinspId);
    final nome = r.nome;
    nomeBase = _nomeArquivo(obra, nome).replaceFirst('Vistoria ', 'Reinspecao ');
    final pasta = Directory(p.join(Db.i.base.path, 'relatorios'));
    await pasta.create(recursive: true);
    if (excel) {
      final b = await Isolate.run(() => montarXlsxReinspecao(obra, nome, entradas));
      caminhoXlsx = p.join(pasta.path, '$nomeBase.xlsx');
      await File(caminhoXlsx).writeAsBytes(b);
    }
    if (pdf) {
      final b = await Isolate.run(() => montarPdfReinspecao(obra, nome, entradas));
      bytesPdf = b;
      try {
        await File(p.join(pasta.path, '$nomeBase.pdf')).writeAsBytes(b);
      } catch (_) {}
    }
  } catch (e) {
    if (context.mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro ao gerar o relatório: $e')));
    }
    return;
  }
  if (!context.mounted) return;
  Navigator.pop(context);
  final b = bytesPdf;
  if (b != null) {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PdfTela(bytes: b, nomeArquivo: '$nomeBase.pdf', caminhoXlsx: caminhoXlsx)),
    );
  } else if (caminhoXlsx != null) {
    await abrirXlsx(context, caminhoXlsx);
  }
}

String _nomeArquivo(String obra, String area) {
  String limpo(String s) => s.replaceAll(RegExp(r'[\\/:*?"<>|]'), '').trim();
  final d = DateTime.now();
  final data = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  return 'Vistoria ${limpo(obra)} - ${limpo(area)} - $data';
}

class PdfTela extends StatelessWidget {
  final Uint8List bytes;
  final String nomeArquivo;
  /// Excel gerado junto (botão na barra para abrir/compartilhar).
  final String? caminhoXlsx;
  const PdfTela({super.key, required this.bytes, required this.nomeArquivo, this.caminhoXlsx});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Relatório'),
          actions: [
            if (caminhoXlsx != null)
              IconButton(
                tooltip: 'Excel da lista',
                icon: const Icon(Icons.table_chart_outlined),
                onPressed: () => abrirXlsx(context, caminhoXlsx!),
              ),
            IconButton(
              tooltip: 'Compartilhar',
              icon: const Icon(Icons.share),
              onPressed: () => Printing.sharePdf(bytes: bytes, filename: nomeArquivo),
            ),
          ],
        ),
        body: PdfPreview(
          build: (_) async => bytes,
          pdfFileName: nomeArquivo,
          canChangePageFormat: false,
          canChangeOrientation: false,
          canDebug: false,
          allowPrinting: true,
          allowSharing: true,
        ),
      );
}
