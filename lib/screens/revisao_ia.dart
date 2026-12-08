import 'dart:async';

import 'package:flutter/material.dart';

import '../db.dart';
import '../ia/biblioteca.dart';
import '../ia/fila.dart';
import '../ia/gemini.dart';
import '../ia/textos.dart';
import '../report/gerar.dart';
import '../report/selecao.dart';
import '../tema.dart';
import '../widgets/comum.dart';
import 'ia_config.dart';
import 'item.dart';

/// Etapa 5: revisão com IA antes do relatório.
/// 1) completar as pendências em lote; 2) avisos de incoerência.
class RevisaoIAScreen extends StatefulWidget {
  final int obraId;
  final List<int> areaIds;
  /// Relatório que estava sendo gerado (volta para ele no fim); sem ele, abre a seleção.
  final ({Map<int, Set<int>> selecao, String rotulo, bool pdf, bool excel})? relatorio;
  const RevisaoIAScreen({super.key, required this.obraId, required this.areaIds, this.relatorio});

  @override
  State<RevisaoIAScreen> createState() => _RevisaoIAScreenState();
}

class _RevisaoIAScreenState extends State<RevisaoIAScreen> {
  List<ItemRevisao>? _itens;
  List<AvisoIA>? _avisos;
  bool _revisando = false;
  String? _erroRevisao;

  @override
  void initState() {
    super.initState();
    _carregar();
    FilaIA.i.mudou.addListener(_redesenhar);
  }

  void _redesenhar() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    FilaIA.i.mudou.removeListener(_redesenhar);
    super.dispose();
  }

  Future<void> _carregar() async {
    final l = <ItemRevisao>[];
    for (final aid in widget.areaIds) {
      final area = await Db.i.area(aid);
      for (final amb in await Db.i.ambientes(aid)) {
        for (final it in await Db.i.itens(amb.id)) {
          l.add((id: it.id, local: '${area.nome} › ${amb.nome}', item: it));
        }
      }
    }
    if (mounted) setState(() => _itens = l);
  }

  List<ItemRevisao> get _pendentes => (_itens ?? const []).where((x) => x.item.incompleto).toList();

  Future<bool> _garantirChave() async {
    await Gemini.i.carregar();
    if (Gemini.i.configurado) return true;
    if (!mounted) return false;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const IAConfigScreen()));
    return Gemini.i.configurado;
  }

  // ---------------------------------------------------------- pendências

  Future<void> _sugerirPendentes() async {
    if (!await _garantirChave()) return;
    for (final x in _pendentes) {
      final s = FilaIA.i.pedido(x.id)?.situacao;
      if (s == SituacaoIA.pronta || s == SituacaoIA.analisando || s == SituacaoIA.naFila) continue;
      await FilaIA.i.enfileirar(x.id);
    }
    unawaited(FilaIA.i.processar());
  }

  /// Preenche só o que falta no item com a sugestão da IA.
  Future<void> _aplicar(ItemRevisao x) async {
    final s = FilaIA.i.pedido(x.id)?.sugestao;
    if (s == null) return;
    final it = await Db.i.item(x.id);
    if (it.descricao.trim().isEmpty) it.descricao = s.descricao;
    if (it.recomendacao.trim().isEmpty) it.recomendacao = s.recomendacao;
    if (it.criticidade.isEmpty) it.criticidade = s.criticidade;
    if (it.prazo.trim().isEmpty) it.prazo = s.prazo;
    if (!it.piso && !it.parede && !it.teto) {
      it.piso = s.piso;
      it.parede = s.parede;
      it.teto = s.teto;
    }
    await Db.i.salvarItem(it);
    await BibliotecaIA.i.adicionar(it);
    await FilaIA.i.descartar(x.id);
  }

  Future<void> _aplicarTodas() async {
    for (final x in _pendentes) {
      if (FilaIA.i.pedido(x.id)?.situacao == SituacaoIA.pronta) await _aplicar(x);
    }
    await _carregar();
  }

  Future<void> _abrir(int id) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ItemScreen(itemId: id)));
    await _carregar();
  }

  // ---------------------------------------------------------- coerência

  Future<void> _revisar() async {
    if (!await _garantirChave()) return;
    setState(() {
      _revisando = true;
      _erroRevisao = null;
    });
    try {
      final completos = (_itens ?? const <ItemRevisao>[]).where((x) => x.item.descricao.trim().isNotEmpty).toList();
      final a = await revisarCoerencia(completos);
      if (mounted) setState(() => _avisos = a);
    } catch (e) {
      if (mounted) setState(() => _erroRevisao = '$e');
    } finally {
      if (mounted) setState(() => _revisando = false);
    }
  }

  // ---------------------------------------------------------- UI

  String _resumo(Item it) {
    final d = it.descricao.trim().isEmpty ? '(sem descrição)' : it.descricao.trim();
    return d.length > 90 ? '${d.substring(0, 90)}…' : d;
  }

  Widget _cartao(IconData icone, String titulo, List<Widget> filhos) => Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              CaixaIcone(icone, Cores.roxo, tamanho: 34),
              const SizedBox(width: 10),
              Expanded(child: Text(titulo, style: Theme.of(context).textTheme.titleMedium)),
            ]),
            const SizedBox(height: 12),
            ...filhos,
          ]),
        ),
      );

  Widget _linhaPendente(ItemRevisao x) {
    final ped = FilaIA.i.pedido(x.id);
    final cs = Theme.of(context).colorScheme;
    final s = ped?.sugestao;
    final it = x.item;
    final sugerido = <String>[
      if (s != null && it.recomendacao.trim().isEmpty) 'Recomendação: ${s.recomendacao}',
      if (s != null && it.criticidade.isEmpty && s.criticidade.isNotEmpty) 'Criticidade: ${s.criticidade}',
      if (s != null && it.prazo.trim().isEmpty && s.prazo.isNotEmpty) 'Prazo: ${s.prazo}',
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _abrir(x.id),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(x.local, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
            const SizedBox(height: 2),
            Text(_resumo(it), style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            switch (ped?.situacao) {
              SituacaoIA.naFila => Text(ped!.erro == null ? 'Aguardando IA…' : 'Aguardando IA — ${ped.erro}',
                  style: const TextStyle(color: Cores.roxo, fontSize: 12.5)),
              SituacaoIA.analisando => const LinearProgressIndicator(color: Cores.roxo),
              SituacaoIA.erro => Text(ped!.erro ?? 'Erro', style: const TextStyle(color: Cores.vermelho, fontSize: 12.5)),
              SituacaoIA.pronta => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final l in sugerido)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(l, style: const TextStyle(color: Cores.roxo)),
                    ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: Cores.roxo),
                      onPressed: () async {
                        await _aplicar(x);
                        await _carregar();
                      },
                      icon: const Icon(Icons.check_rounded),
                      label: const Text('Usar'),
                    ),
                  ),
                ]),
              null => Text('Falta: ${it.faltando.join(', ')}', style: const TextStyle(color: Cores.ambar, fontSize: 12.5)),
            },
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final itens = _itens;
    final pend = _pendentes;
    final prontas = pend.where((x) => FilaIA.i.pedido(x.id)?.situacao == SituacaoIA.pronta).length;
    final porId = {for (final x in itens ?? const <ItemRevisao>[]) x.id: x};
    final miudo = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12.5);

    return Scaffold(
      appBar: AppBar(title: const Text('Revisar com IA')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54), backgroundColor: Cores.marinho),
            onPressed: itens == null
                ? null
                : () {
                    final r = widget.relatorio;
                    if (r == null) {
                      abrirRelatorio(context,
                          obraId: widget.obraId, areaId: widget.areaIds.length == 1 ? widget.areaIds.first : null);
                    } else {
                      gerarRelatorio(context,
                          obraId: widget.obraId,
                          selecao: r.selecao,
                          rotulo: r.rotulo,
                          pdf: r.pdf,
                          excel: r.excel,
                          oferecerIA: false);
                    }
                  },
            icon: const Icon(Icons.picture_as_pdf_rounded),
            label: const Text('Gerar relatório', style: TextStyle(fontSize: 16)),
          ),
        ),
      ),
      body: itens == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              _cartao(Icons.playlist_add_check_rounded, 'Completar pendências (${pend.length})', [
                if (pend.isEmpty)
                  const Text('Nenhuma patologia incompleta. 👍')
                else ...[
                  Text('A IA sugere o que falta (recomendação, criticidade, prazo) a partir das fotos e da '
                      'descrição. Só o que está vazio é preenchido, e só quando você tocar em "Usar".',
                      style: miudo),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Cores.roxo, minimumSize: const Size.fromHeight(48)),
                    onPressed: _sugerirPendentes,
                    icon: const Icon(Icons.auto_awesome_rounded),
                    label: Text('Sugerir para as ${pend.length} pendentes'),
                  ),
                  if (prontas > 0) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                      onPressed: _aplicarTodas,
                      icon: const Icon(Icons.done_all_rounded),
                      label: Text('Usar as $prontas sugestões prontas'),
                    ),
                  ],
                  const SizedBox(height: 12),
                  for (final x in pend) _linhaPendente(x),
                ],
              ]),
              const SizedBox(height: 12),
              _cartao(Icons.rule_rounded, 'Coerência do relatório', [
                Text('A IA confere criticidade x descrição, prazo x criticidade, recomendações, itens repetidos '
                    'e erros de digitação. Toque num aviso para abrir a patologia.',
                    style: miudo),
                const SizedBox(height: 10),
                if (_revisando)
                  const LinearProgressIndicator(color: Cores.roxo)
                else
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Cores.roxo, minimumSize: const Size.fromHeight(48)),
                    onPressed: itens.isEmpty ? null : _revisar,
                    icon: const Icon(Icons.fact_check_rounded),
                    label: Text(_avisos == null ? 'Revisar coerência' : 'Revisar de novo'),
                  ),
                if (_erroRevisao != null) ...[
                  const SizedBox(height: 10),
                  Text(_erroRevisao!, style: const TextStyle(color: Cores.vermelho)),
                ],
                if (_avisos != null && !_revisando) ...[
                  const SizedBox(height: 12),
                  if (_avisos!.isEmpty)
                    const Row(children: [
                      Icon(Icons.verified_rounded, color: Cores.verde),
                      SizedBox(width: 8),
                      Expanded(child: Text('Nenhuma incoerência encontrada.')),
                    ]),
                  for (final a in _avisos!)
                    if (porId[a.itemId] != null)
                      Card(
                        color: Cores.ambar.withValues(alpha: 0.10),
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: const Icon(Icons.warning_amber_rounded, color: Cores.ambar),
                          title: Text(a.aviso),
                          subtitle: Text('${porId[a.itemId]!.local} · ${_resumo(porId[a.itemId]!.item)}'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => _abrir(a.itemId),
                        ),
                      ),
                ],
              ]),
            ]),
    );
  }
}
