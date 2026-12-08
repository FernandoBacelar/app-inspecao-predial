import 'dart:io';

import 'package:flutter/material.dart';

import '../db.dart';
import '../ia/fila.dart';
import '../tema.dart';
import '../widgets/comum.dart';
import 'ia_conferencia.dart';
import 'ia_lote.dart';
import 'item.dart';

/// Lista de patologias de um ambiente.
class AmbienteScreen extends StatefulWidget {
  final int ambienteId;
  const AmbienteScreen({super.key, required this.ambienteId});

  @override
  State<AmbienteScreen> createState() => _AmbienteScreenState();
}

class _AmbienteScreenState extends State<AmbienteScreen> {
  Ambiente? _amb;
  Area? _area;
  List<Item>? _itens;

  @override
  void initState() {
    super.initState();
    _carregar();
    Db.i.mudancasRemotas.addListener(_recarregar);
    FilaIA.i.mudou.addListener(_redesenhar);
  }

  void _redesenhar() {
    if (mounted) setState(() {});
  }

  void _recarregar() => _carregar();

  @override
  void dispose() {
    Db.i.mudancasRemotas.removeListener(_recarregar);
    FilaIA.i.mudou.removeListener(_redesenhar);
    super.dispose();
  }

  Future<void> _carregar() async {
    final a = await Db.i.ambiente(widget.ambienteId);
    final ar = await Db.i.area(a.areaId);
    final l = await Db.i.itens(widget.ambienteId);
    if (mounted) {
      setState(() {
        _amb = a;
        _area = ar;
        _itens = l;
      });
    }
  }

  Future<void> _nova() async {
    final id = await Db.i.criarItem(widget.ambienteId);
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ItemScreen(itemId: id, novo: true)));
    _carregar();
  }

  Future<void> _editar(Item it) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ItemScreen(itemId: it.id)));
    _carregar();
  }

  Future<void> _semPatologias(bool v) async {
    await Db.i.atualizarAmbiente(widget.ambienteId, semPatologias: v);
    _carregar();
  }

  @override
  Widget build(BuildContext context) {
    final itens = _itens;
    final amb = _amb;
    final pend = itens?.where((i) => i.incompleto).length ?? 0;
    final fotos = itens?.fold<int>(0, (s, i) => s + i.fotos.length) ?? 0;
    final criticas = itens?.where((i) => i.criticidade == 'Crítica').length ?? 0;

    return PaginaPainel(
      tituloBarra: 'Ambiente',
      fab: (itens == null || itens.isEmpty)
          ? null
          : FloatingActionButton.extended(
              onPressed: _nova,
              icon: const Icon(Icons.add_a_photo_rounded),
              label: const Text('Nova patologia'),
            ),
      painel: Painel(
        sobretitulo: _area?.nome,
        titulo: amb?.nome ?? '',
        subtitulo: amb == null ? null : infoStatus(amb.status).$3,
        indicadores: [
          Indicador(Icons.report_outlined, '${itens?.length ?? 0}', 'Patologias'),
          Indicador(Icons.photo_camera_outlined, '$fotos', 'Fotos'),
          criticas > 0
              ? Indicador(Icons.local_fire_department_outlined, '$criticas', 'Críticas',
                  destaque: const Color(0xFFFF8A80))
              : Indicador(Icons.pending_actions_outlined, '$pend', 'Pendentes',
                  destaque: pend > 0 ? Cores.ambar : null),
        ],
      ),
      slivers: [
        if (itens == null || amb == null)
          const SliverFillRemaining(child: Center(child: CircularProgressIndicator()))
        else if (itens.isEmpty)
          SliverToBoxAdapter(child: _semItens(amb))
        else ...[
          SliverToBoxAdapter(child: _barraIA(itens)),
          const SliverToBoxAdapter(child: TituloSecao('Patologias')),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 420,
                mainAxisExtent: 300,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
              ),
              delegate: SliverChildBuilderDelegate(
                (_, i) => _CartaoPatologia(itens[i], i + 1, () => _editar(itens[i])),
                childCount: itens.length,
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// IA em várias fotos (lote) e atalho para as sugestões deste ambiente.
  Widget _barraIA(List<Item> itens) {
    final pedidos = itens.where((i) => FilaIA.i.pedido(i.id) != null).length;
    final prontas = itens.where((i) => FilaIA.i.pedido(i.id)?.situacao == SituacaoIA.pronta).length;
    Future<void> abrir(Widget tela) async {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => tela));
      _carregar();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Wrap(spacing: 10, runSpacing: 10, children: [
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: Cores.roxo, minimumSize: const Size(0, 48)),
          onPressed: () => abrir(IALoteScreen(ambienteId: widget.ambienteId)),
          icon: const Icon(Icons.auto_awesome_rounded),
          label: const Text('IA em várias fotos'),
        ),
        if (pedidos > 0)
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48), foregroundColor: Cores.roxo),
            onPressed: () => abrir(ConferenciaIAScreen(ambienteId: widget.ambienteId)),
            icon: const Icon(Icons.fact_check_rounded),
            label: Text(prontas > 0 ? 'Sugestões da IA ($prontas pronta(s))' : 'Sugestões da IA (em andamento)'),
          ),
      ]),
    );
  }

  Widget _semItens(Ambiente amb) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 40),
      child: Column(children: [
        if (amb.semPatologias) ...[
          Container(
            width: 112,
            height: 112,
            decoration: BoxDecoration(color: Cores.verde.withValues(alpha: 0.12), shape: BoxShape.circle),
            child: const Icon(Icons.verified_rounded, size: 60, color: Cores.verde),
          ),
          const SizedBox(height: 16),
          Text('Inspecionado sem patologias aparentes',
              style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
          const SizedBox(height: 6),
          Text('Este ambiente aparece no relatório como vistoriado e sem pontos a corrigir.',
              textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant)),
          const SizedBox(height: 20),
          OutlinedButton.icon(
              onPressed: () => _semPatologias(false), icon: const Icon(Icons.undo), label: const Text('Desmarcar')),
        ] else ...[
          Text('O que você encontrou aqui?', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 18),
          _BotaoGrande(
            icone: Icons.add_a_photo_rounded,
            titulo: 'Registrar patologia',
            texto: 'Tirar foto e ditar a descrição',
            cor: Cores.marinho,
            onTap: _nova,
          ),
          const SizedBox(height: 12),
          _BotaoGrande(
            icone: Icons.verified_rounded,
            titulo: 'Sem patologias aparentes',
            texto: 'Marcar como inspecionado, sem foto',
            cor: Cores.verde,
            onTap: () => _semPatologias(true),
          ),
        ],
      ]),
    );
  }
}

class _BotaoGrande extends StatelessWidget {
  final IconData icone;
  final String titulo, texto;
  final Color cor;
  final VoidCallback onTap;
  const _BotaoGrande({required this.icone, required this.titulo, required this.texto, required this.cor, required this.onTap});

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Material(
          color: cor,
          borderRadius: BorderRadius.circular(24),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Row(children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(18)),
                  child: Icon(icone, color: Colors.white, size: 30),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(titulo, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(texto, style: const TextStyle(color: Colors.white70)),
                  ]),
                ),
                const Icon(Icons.arrow_forward_rounded, color: Colors.white),
              ]),
            ),
          ),
        ),
      );
}

class _CartaoPatologia extends StatelessWidget {
  final Item it;
  final int n;
  final VoidCallback onTap;
  const _CartaoPatologia(this.it, this.n, this.onTap);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final locais = [if (it.piso) 'Piso', if (it.parede) 'Parede', if (it.teto) 'Teto'];
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // Foto com etiquetas por cima
          SizedBox(
            height: 160,
            child: Stack(fit: StackFit.expand, children: [
              it.fotos.isEmpty
                  ? Container(
                      color: cs.surfaceContainerHighest,
                      child: Icon(Icons.no_photography_outlined, size: 40, color: cs.outline),
                    )
                  : Image.file(File(it.fotos.first.caminho), fit: BoxFit.cover, cacheWidth: 700),
              // degradê para dar leitura às etiquetas
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.center,
                    colors: [Color(0x88000000), Color(0x00000000)],
                  ),
                ),
              ),
              Positioned(
                left: 10,
                top: 10,
                child: _Pilula('#$n', Colors.white, Colors.black.withValues(alpha: 0.45)),
              ),
              if (it.criticidade.isNotEmpty)
                Positioned(
                  right: 10,
                  top: 10,
                  child: _Pilula(it.criticidade, Colors.white, Cores.criticidade(it.criticidade)),
                ),
              if (it.fotos.length > 1)
                Positioned(
                  right: 10,
                  bottom: 10,
                  child: _Pilula('${it.fotos.length} fotos', Colors.white, Colors.black.withValues(alpha: 0.55),
                      icone: Icons.photo_library_outlined),
                ),
            ]),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  it.descricao.isEmpty ? '(sem descrição)' : it.descricao,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontSize: 15, height: 1.3),
                ),
                const Spacer(),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  for (final l in locais) Etiqueta(l, Cores.marinhoClaro),
                  if (it.prazo.isNotEmpty) Etiqueta(it.prazo, cs.onSurfaceVariant, icone: Icons.schedule_rounded),
                  if (it.incompleto)
                    Etiqueta('Falta: ${it.faltando.join(', ')}', Cores.ambar, icone: Icons.edit_note_rounded),
                  ...switch (FilaIA.i.pedido(it.id)?.situacao) {
                    SituacaoIA.naFila || SituacaoIA.analisando =>
                      [const Etiqueta('Aguardando IA', Cores.roxo, icone: Icons.hourglass_top_rounded)],
                    SituacaoIA.pronta => [const Etiqueta('Sugestão da IA', Cores.roxo, icone: Icons.auto_awesome_rounded)],
                    _ => const <Widget>[],
                  },
                ]),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Pilula extends StatelessWidget {
  final String texto;
  final Color cor, fundo;
  final IconData? icone;
  const _Pilula(this.texto, this.cor, this.fundo, {this.icone});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: fundo, borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icone != null) ...[Icon(icone, size: 14, color: cor), const SizedBox(width: 4)],
          Text(texto, style: TextStyle(color: cor, fontWeight: FontWeight.w800, fontSize: 12)),
        ]),
      );
}
