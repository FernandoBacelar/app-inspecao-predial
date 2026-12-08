import 'package:flutter/material.dart';

import '../db.dart';
import '../tema.dart';

const meses = ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];

/// Data no formato do relatório: 31/jul/19
String dataCurta(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${meses[d.month - 1]}/${(d.year % 100).toString().padLeft(2, '0')}';

/// Período da vistoria (primeira e última foto): "em 02/dez/26" ou "02/dez/26 a 05/dez/26".
String periodoTexto(DateTime? inicio, DateTime? fim, {bool longo = false}) {
  if (inicio == null || fim == null) return 'sem fotos';
  final a = longo ? dataNumerica(inicio) : dataCurta(inicio);
  final b = longo ? dataNumerica(fim) : dataCurta(fim);
  if (a == b) return 'em $a';
  return longo ? 'entre $a e $b' : '$a a $b';
}

/// 02/12/2026
String dataNumerica(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Largura a partir da qual consideramos o Fold aberto.
bool telaLarga(BuildContext context) => MediaQuery.sizeOf(context).width >= 700;

// ---------------------------------------------------------------------------
// Diálogos
// ---------------------------------------------------------------------------

/// Diálogo para digitar um nome, com sugestões em chips (um toque preenche).
Future<String?> pedirNome(
  BuildContext context, {
  required String titulo,
  String inicial = '',
  List<String> sugestoes = const [],
  IconData icone = Icons.edit_outlined,
}) {
  final ctrl = TextEditingController(text: inicial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: Icon(icone, size: 32, color: Theme.of(ctx).colorScheme.primary),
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
                onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
              ),
              if (sugestoes.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text('Sugestões', style: Theme.of(ctx).textTheme.labelMedium),
                const SizedBox(height: 6),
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
      icon: const Icon(Icons.delete_outline, color: Cores.vermelho, size: 32),
      title: Text(titulo),
      content: Text(texto),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Cores.vermelho),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(ok),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Menu de opções (bottom sheet) com cabeçalho.
Future<String?> menuOpcoes(BuildContext context, String titulo, List<OpcaoMenu> opcoes) {
  return showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(titulo, style: Theme.of(ctx).textTheme.titleLarge, textAlign: TextAlign.center),
          ),
          for (final o in opcoes)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: _CaixaIcone(o.icone, o.cor ?? Theme.of(ctx).colorScheme.primary, tamanho: 40),
              title: Text(o.texto, style: TextStyle(color: o.cor == Cores.vermelho ? Cores.vermelho : null)),
              subtitle: o.detalhe == null ? null : Text(o.detalhe!),
              onTap: () => Navigator.pop(ctx, o.valor),
            ),
        ]),
      ),
    ),
  );
}

class OpcaoMenu {
  final String valor, texto;
  final String? detalhe;
  final IconData icone;
  final Color? cor;
  const OpcaoMenu(this.valor, this.icone, this.texto, {this.detalhe, this.cor});
}

// ---------------------------------------------------------------------------
// Elementos visuais
// ---------------------------------------------------------------------------

class _CaixaIcone extends StatelessWidget {
  final IconData icone;
  final Color cor;
  final double tamanho;
  const _CaixaIcone(this.icone, this.cor, {this.tamanho = 48});

  @override
  Widget build(BuildContext context) => Container(
        width: tamanho,
        height: tamanho,
        decoration: BoxDecoration(
          color: cor.withValues(alpha: 0.13),
          borderRadius: BorderRadius.circular(tamanho * 0.32),
        ),
        child: Icon(icone, color: cor, size: tamanho * 0.52),
      );
}

class CaixaIcone extends _CaixaIcone {
  const CaixaIcone(super.icone, super.cor, {super.tamanho});
}

/// Cabeçalho colorido (azul-marinho) que continua a AppBar, com
/// título grande, subtítulo e indicadores.
class Painel extends StatelessWidget {
  final String? sobretitulo;
  final String titulo;
  final String? subtitulo;
  final List<Indicador> indicadores;
  final double? progresso;
  final String? rotuloProgresso;

  const Painel({
    super.key,
    this.sobretitulo,
    required this.titulo,
    this.subtitulo,
    this.indicadores = const [],
    this.progresso,
    this.rotuloProgresso,
  });

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Container(
      decoration: const BoxDecoration(
        gradient: Cores.gradiente,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
      child: Stack(children: [
        // Marca d'água discreta
        Positioned(
          right: -18,
          top: -10,
          child: Icon(Icons.domain, size: 150, color: Colors.white.withValues(alpha: 0.06)),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (sobretitulo != null)
            Text(sobretitulo!.toUpperCase(),
                style: tt.labelMedium?.copyWith(color: Cores.ambar, letterSpacing: 1.4, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(titulo, style: tt.headlineSmall?.copyWith(color: Colors.white)),
          if (subtitulo != null) ...[
            const SizedBox(height: 4),
            Text(subtitulo!, style: tt.bodyMedium?.copyWith(color: Colors.white70)),
          ],
          if (progresso != null) ...[
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: progresso,
                    minHeight: 8,
                    backgroundColor: Colors.white.withValues(alpha: 0.15),
                    color: Cores.ambar,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(rotuloProgresso ?? '${(progresso! * 100).round()}%',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            ]),
          ],
          if (indicadores.isNotEmpty) ...[
            const SizedBox(height: 18),
            Row(children: [
              for (var i = 0; i < indicadores.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(child: indicadores[i]),
              ],
            ]),
          ],
        ]),
      ]),
    );
  }
}

/// Um número com rótulo dentro do Painel.
class Indicador extends StatelessWidget {
  final IconData icone;
  final String valor;
  final String rotulo;
  final Color? destaque;
  const Indicador(this.icone, this.valor, this.rotulo, {super.key, this.destaque});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icone, size: 18, color: destaque ?? Colors.white70),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(valor,
                style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
          ),
          Text(rotulo,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70, fontSize: 11.5)),
        ]),
      );
}

/// Título de seção dentro das listas.
class TituloSecao extends StatelessWidget {
  final String texto;
  final Widget? acao;
  const TituloSecao(this.texto, {super.key, this.acao});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 12, 8),
        child: Row(children: [
          Expanded(
            child: Text(texto.toUpperCase(),
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w800,
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
          if (acao != null) acao!,
        ]),
      );
}

/// Pequena etiqueta colorida (ex.: criticidade, "3 pendentes").
class Etiqueta extends StatelessWidget {
  final String texto;
  final Color cor;
  final IconData? icone;
  const Etiqueta(this.texto, this.cor, {super.key, this.icone});

  factory Etiqueta.criticidade(String c) => Etiqueta(c, Cores.criticidade(c), icone: Icons.circle);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: cor.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icone != null) ...[Icon(icone, size: icone == Icons.circle ? 8 : 13, color: cor), const SizedBox(width: 4)],
          Text(texto, style: TextStyle(color: cor, fontSize: 12, fontWeight: FontWeight.w700)),
        ]),
      );
}

/// Cartão de lista padrão: ícone colorido, título, linha de detalhes e etiquetas.
class CartaoEntrada extends StatelessWidget {
  final IconData icone;
  final Color cor;
  final String titulo;
  final String? subtitulo;
  final List<Widget> etiquetas;
  final double? progresso;
  final VoidCallback onTap;
  final VoidCallback? onMenu;

  const CartaoEntrada({
    super.key,
    required this.icone,
    required this.cor,
    required this.titulo,
    this.subtitulo,
    this.etiquetas = const [],
    this.progresso,
    required this.onTap,
    this.onMenu,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onMenu,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 4, 14),
          child: Row(children: [
            _CaixaIcone(icone, cor, tamanho: 52),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(titulo,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium),
                if (subtitulo != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitulo!,
                      style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ],
                if (etiquetas.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 4, children: etiquetas),
                ],
                if (progresso != null) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: progresso,
                      minHeight: 6,
                      backgroundColor: cs.surfaceContainerHighest,
                      color: progresso! >= 1 ? Cores.verde : cs.primary,
                    ),
                  ),
                ],
              ]),
            ),
            if (onMenu != null)
              IconButton(icon: const Icon(Icons.more_vert), onPressed: onMenu)
            else
              const Padding(padding: EdgeInsets.only(right: 8), child: Icon(Icons.chevron_right)),
          ]),
        ),
      ),
    );
  }
}

/// Lista de cartões em uma coluna (Fold fechado) ou grade (Fold aberto).
class ListaCartoes extends StatelessWidget {
  final int quantidade;
  final Widget Function(int) item;
  final double alturaGrade;
  const ListaCartoes({super.key, required this.quantidade, required this.item, this.alturaGrade = 150});

  @override
  Widget build(BuildContext context) {
    if (telaLarga(context)) {
      return SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
        sliver: SliverGrid(
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 460,
            mainAxisExtent: alturaGrade,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
          ),
          delegate: SliverChildBuilderDelegate((_, i) => item(i), childCount: quantidade),
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
      sliver: SliverList.separated(
        itemCount: quantidade,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (_, i) => item(i),
      ),
    );
  }
}

/// Informações de status do ambiente.
(IconData, Color, String) infoStatus(StatusAmbiente s) => switch (s) {
      StatusAmbiente.naoInspecionado => (Icons.hourglass_empty_rounded, Cores.cinza, 'A inspecionar'),
      StatusAmbiente.semPatologia => (Icons.verified_rounded, Cores.verde, 'Sem patologias aparentes'),
      StatusAmbiente.comPatologia => (Icons.report_rounded, Cores.vermelho, 'Com patologias'),
      StatusAmbiente.incompleto => (Icons.pending_actions_rounded, Cores.ambar, 'Incompleto'),
    };

class Vazio extends StatelessWidget {
  final IconData icone;
  final String titulo;
  final String texto;
  const Vazio(this.icone, this.titulo, this.texto, {super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 48, 32, 120),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 112,
          height: 112,
          decoration: BoxDecoration(color: cs.primary.withValues(alpha: 0.08), shape: BoxShape.circle),
          child: Icon(icone, size: 54, color: cs.primary),
        ),
        const SizedBox(height: 20),
        Text(titulo, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Text(texto,
            textAlign: TextAlign.center,
            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 15, height: 1.4)),
      ]),
    );
  }
}

/// Estrutura padrão das telas de lista: AppBar marinho + Painel + conteúdo.
class PaginaPainel extends StatelessWidget {
  final String tituloBarra;
  final List<Widget> acoes;
  final Widget painel;
  final List<Widget> slivers;
  final Widget? fab;
  final Future<void> Function()? onRefresh;

  const PaginaPainel({
    super.key,
    required this.tituloBarra,
    this.acoes = const [],
    required this.painel,
    required this.slivers,
    this.fab,
    this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final scroll = CustomScrollView(slivers: [
      SliverAppBar(pinned: true, title: Text(tituloBarra), actions: acoes),
      SliverToBoxAdapter(child: painel),
      ...slivers,
    ]);
    return Scaffold(
      floatingActionButton: fab,
      body: onRefresh == null ? scroll : RefreshIndicator(onRefresh: onRefresh!, child: scroll),
    );
  }
}
