import 'package:flutter/material.dart';

import '../db.dart';

const meses = ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];

/// Data no formato do relatório: 31/jul/19
String dataCurta(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${meses[d.month - 1]}/${(d.year % 100).toString().padLeft(2, '0')}';

/// Largura a partir da qual consideramos o Fold aberto.
bool telaLarga(BuildContext context) => MediaQuery.sizeOf(context).width >= 700;

/// Diálogo para digitar um nome, com sugestões em chips (um toque preenche).
Future<String?> pedirNome(
  BuildContext context, {
  required String titulo,
  String inicial = '',
  List<String> sugestoes = const [],
}) {
  final ctrl = TextEditingController(text: inicial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(titulo),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(border: OutlineInputBorder()),
                onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
              ),
              if (sugestoes.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final s in sugestoes)
                      ActionChip(
                        label: Text(s),
                        onPressed: () {
                          ctrl.text = s;
                          ctrl.selection = TextSelection.collapsed(offset: s.length);
                        },
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('OK')),
      ],
    ),
  ).then((v) => (v == null || v.isEmpty) ? null : v);
}

Future<bool> confirmar(BuildContext context, String titulo, String texto,
    {String ok = 'Excluir'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(titulo),
      content: Text(texto),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ok)),
      ],
    ),
  );
  return r ?? false;
}

/// Ícone do status do ambiente.
class StatusIcone extends StatelessWidget {
  final StatusAmbiente status;
  const StatusIcone(this.status, {super.key});

  static (IconData, Color, String) info(StatusAmbiente s) => switch (s) {
        StatusAmbiente.naoInspecionado => (Icons.radio_button_unchecked, Colors.grey, 'Não inspecionado'),
        StatusAmbiente.semPatologia => (Icons.check_circle, Colors.green, 'Sem patologias aparentes'),
        StatusAmbiente.comPatologia => (Icons.report, Colors.red, 'Com patologias'),
        StatusAmbiente.incompleto => (Icons.warning_amber_rounded, Colors.orange, 'Incompleto'),
      };

  @override
  Widget build(BuildContext context) {
    final (icone, cor, texto) = info(status);
    return Tooltip(message: texto, child: Icon(icone, color: cor, size: 30));
  }
}

class Vazio extends StatelessWidget {
  final IconData icone;
  final String texto;
  const Vazio(this.icone, this.texto, {super.key});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icone, size: 64, color: Theme.of(context).colorScheme.outline),
              const SizedBox(height: 12),
              Text(texto, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
            ],
          ),
        ),
      );
}
