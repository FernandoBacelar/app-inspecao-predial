import 'dart:io';

import 'package:flutter/material.dart';

import '../db.dart';
import '../ia/aplicar.dart';
import '../ia/fila.dart';
import '../tema.dart';
import '../widgets/comum.dart';
import 'item.dart';

/// Sugestões da IA de um ambiente, todas juntas: acompanhar o andamento,
/// usar uma a uma, usar todas de uma vez ou abrir cada patologia para conferir.
class ConferenciaIAScreen extends StatefulWidget {
  final int ambienteId;
  const ConferenciaIAScreen({super.key, required this.ambienteId});

  @override
  State<ConferenciaIAScreen> createState() => _ConferenciaIAScreenState();
}

class _ConferenciaIAScreenState extends State<ConferenciaIAScreen> {
  List<Item>? _itens;
  bool _aplicando = false;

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
    final l = await Db.i.itens(widget.ambienteId);
    if (mounted) setState(() => _itens = l);
  }

  List<Item> get _comPedido => (_itens ?? const <Item>[]).where((i) => FilaIA.i.pedido(i.id) != null).toList();

  List<Item> get _prontas =>
      _comPedido.where((i) => FilaIA.i.pedido(i.id)!.situacao == SituacaoIA.pronta).toList();

  Future<void> _usarTodas() async {
    final prontas = _prontas;
    if (prontas.isEmpty) return;
    final modo = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.done_all_rounded, color: Cores.roxo, size: 34),
        title: Text('Usar ${prontas.length} sugestão(ões)?'),
        content: const Text(
            'Preencher só o que está vazio mantém o que você já escreveu.\n'
            'Substituir tudo troca descrição, local, recomendação, criticidade e prazo pelas sugestões da IA.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          OutlinedButton(onPressed: () => Navigator.pop(ctx, 'tudo'), child: const Text('Substituir tudo')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Cores.roxo),
            onPressed: () => Navigator.pop(ctx, 'vazios'),
            child: const Text('Só o que está vazio'),
          ),
        ],
      ),
    );
    if (modo == null) return;
    setState(() => _aplicando = true);
    var n = 0;
    try {
      for (final it in prontas) {
        if (await aplicarSugestao(it.id, soVazios: modo == 'vazios')) n++;
      }
    } finally {
      await _carregar();
      if (mounted) {
        setState(() => _aplicando = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$n patologia(s) preenchida(s).')));
      }
    }
  }

  Future<void> _abrir(Item it) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ItemScreen(itemId: it.id)));
    await _carregar();
  }

  @override
  Widget build(BuildContext context) {
    final itens = _itens;
    final lista = _comPedido;
    final prontas = _prontas.length;
    final andamento = lista
        .where((i) => const [SituacaoIA.naFila, SituacaoIA.analisando].contains(FilaIA.i.pedido(i.id)!.situacao))
        .length;
    final cs = Theme.of(context).colorScheme;
    final numero = {for (var i = 0; i < (itens?.length ?? 0); i++) itens![i].id: i + 1};

    return Scaffold(
      appBar: AppBar(title: const Text('Sugestões da IA')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Cores.roxo, minimumSize: const Size.fromHeight(54)),
            onPressed: prontas == 0 || _aplicando ? null : _usarTodas,
            icon: const Icon(Icons.done_all_rounded),
            label: Text(prontas == 0 ? 'Nenhuma sugestão pronta ainda' : 'Usar todas ($prontas)',
                style: const TextStyle(fontSize: 16)),
          ),
        ),
      ),
      body: itens == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
              if (_aplicando) const LinearProgressIndicator(color: Cores.roxo),
              Text(
                lista.isEmpty
                    ? 'Nenhum pedido da IA neste ambiente.'
                    : '$prontas pronta(s)${andamento > 0 ? ' · $andamento em andamento (pode sair desta tela; continua sozinho)' : ''}. '
                        'Toque em "Abrir" para conferir com a foto e usar Anterior/Próxima.',
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              for (final it in lista) _cartao(it, numero[it.id] ?? 0),
            ]),
    );
  }

  Widget _cartao(Item it, int n) {
    final ped = FilaIA.i.pedido(it.id)!;
    final s = ped.sugestao;
    final cs = Theme.of(context).colorScheme;
    final foto = it.fotos.where((f) => File(f.caminho).existsSync()).firstOrNull;
    Widget campo(String rotulo, String valor) => valor.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text.rich(TextSpan(children: [
              TextSpan(text: '$rotulo: ', style: const TextStyle(color: Cores.roxo, fontWeight: FontWeight.w700)),
              TextSpan(text: valor),
            ])),
          );
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: foto == null
                  ? Container(width: 72, height: 72, color: cs.surfaceContainerHighest, child: const Icon(Icons.notes_rounded))
                  : Image.file(File(foto.caminho), width: 72, height: 72, fit: BoxFit.cover, cacheWidth: 220),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Patologia $n', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
                Text(
                  it.descricao.trim().isEmpty ? '(sem descrição)' : it.descricao.trim(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                switch (ped.situacao) {
                  SituacaoIA.naFila => Text(ped.erro == null ? 'Aguardando IA…' : 'Aguardando IA — ${ped.erro}',
                      style: const TextStyle(color: Cores.roxo, fontSize: 12.5)),
                  SituacaoIA.analisando => const LinearProgressIndicator(color: Cores.roxo),
                  SituacaoIA.erro =>
                    Text(ped.erro ?? 'Erro', style: const TextStyle(color: Cores.vermelho, fontSize: 12.5)),
                  SituacaoIA.pronta => const Etiqueta('Sugestão pronta', Cores.roxo, icone: Icons.auto_awesome_rounded),
                },
              ]),
            ),
          ]),
          if (s != null && ped.situacao == SituacaoIA.pronta) ...[
            const SizedBox(height: 8),
            if (s.observacao.isNotEmpty) campo('Atenção', s.observacao),
            campo('Descrição', s.descricao),
            campo('Onde', [if (s.piso) 'Piso', if (s.parede) 'Parede', if (s.teto) 'Teto'].join(', ')),
            campo('Recomendação', s.recomendacao),
            campo('Criticidade', s.criticidade),
            campo('Prazo', s.prazo),
          ],
          const SizedBox(height: 6),
          Wrap(alignment: WrapAlignment.end, spacing: 4, children: [
            TextButton(
              onPressed: _aplicando
                  ? null
                  : () async {
                      await FilaIA.i.descartar(it.id);
                      await _carregar();
                    },
              child: Text(ped.situacao == SituacaoIA.pronta ? 'Descartar' : 'Cancelar'),
            ),
            TextButton.icon(onPressed: () => _abrir(it), icon: const Icon(Icons.open_in_new_rounded, size: 18), label: const Text('Abrir')),
            if (ped.situacao == SituacaoIA.pronta)
              FilledButton.tonalIcon(
                onPressed: _aplicando
                    ? null
                    : () async {
                        await aplicarSugestao(it.id, soVazios: false);
                        await _carregar();
                      },
                icon: const Icon(Icons.check_rounded),
                label: const Text('Usar tudo'),
              ),
          ]),
        ]),
      ),
    );
  }
}
