import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:printing/printing.dart';

import '../db.dart';
import '../ia/gemini.dart';
import '../screens/revisao_ia.dart';
import 'pdf_relatorio.dart';

Future<Uint8List> _emSegundoPlano(String obra, List<RelArea> areas) =>
    Isolate.run(() => montarPdf(obra, areas));

/// Junta os dados, avisa sobre itens incompletos e abre o PDF para ver/compartilhar.
Future<void> gerarRelatorio(BuildContext context,
    {required int obraId, required List<int> areaIds, bool oferecerIA = true}) async {
  await Gemini.i.carregar();
  final comIA = oferecerIA && Gemini.i.configurado;
  final obra = await Db.i.obra(obraId);
  final dados = <RelArea>[];
  final pendencias = <String>[];

  for (final id in areaIds) {
    final area = await Db.i.area(id);
    final ambs = <RelAmbiente>[];
    for (final a in await Db.i.ambientes(id)) {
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
    dados.add(RelArea(area.nome, area.data, ambs, parecerTexto: area.parecer));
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
          context, MaterialPageRoute(builder: (_) => RevisaoIAScreen(obraId: obraId, areaIds: areaIds)));
      return;
    }
    if (seguir != 'gerar') return;
  }

  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      content: Row(children: [CircularProgressIndicator(), SizedBox(width: 20), Text('Gerando PDF…')]),
    ),
  );
  Uint8List bytes;
  try {
    bytes = await _emSegundoPlano(obra.nome, dados);
  } catch (e) {
    if (context.mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro ao gerar PDF: $e')));
    }
    return;
  }
  if (!context.mounted) return;
  Navigator.pop(context);

  // Guarda uma cópia no celular
  final nomeArq = _nomeArquivo(obra.nome, dados.length == 1 ? dados.first.nome : 'Completo');
  try {
    final pasta = Directory(p.join(Db.i.base.path, 'relatorios'));
    await pasta.create(recursive: true);
    await File(p.join(pasta.path, nomeArq)).writeAsBytes(bytes);
  } catch (_) {}

  if (!context.mounted) return;
  await Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => PdfTela(bytes: bytes, nomeArquivo: nomeArq)),
  );
}

String _nomeArquivo(String obra, String area) {
  String limpo(String s) => s.replaceAll(RegExp(r'[\\/:*?"<>|]'), '').trim();
  final d = DateTime.now();
  final data = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  return 'Vistoria ${limpo(obra)} - ${limpo(area)} - $data.pdf';
}

class PdfTela extends StatelessWidget {
  final Uint8List bytes;
  final String nomeArquivo;
  const PdfTela({super.key, required this.bytes, required this.nomeArquivo});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Relatório'),
          actions: [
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
