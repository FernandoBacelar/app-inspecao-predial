import 'dart:io';

import 'package:flutter/material.dart';

import '../db.dart';
import '../widgets/comum.dart';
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
  List<Item>? _itens;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final a = await Db.i.ambiente(widget.ambienteId);
    final l = await Db.i.itens(widget.ambienteId);
    if (mounted) setState(() {
      _amb = a;
      _itens = l;
    });
  }

  Future<void> _nova() async {
    final id = await Db.i.criarItem(widget.ambienteId);
    if (!mounted) return;
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => ItemScreen(itemId: id, novo: true)));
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
    final largura = telaLarga(context);
    return Scaffold(
      appBar: AppBar(title: Text(amb?.nome ?? '')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _nova,
        icon: const Icon(Icons.add_a_photo),
        label: const Text('Nova patologia'),
      ),
      body: (itens == null || amb == null)
          ? const Center(child: CircularProgressIndicator())
          : itens.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(amb.semPatologias ? Icons.check_circle : Icons.search,
                          size: 72, color: amb.semPatologias ? Colors.green : Colors.grey),
                      const SizedBox(height: 16),
                      Text(
                        amb.semPatologias
                            ? 'Inspecionado sem patologias aparentes'
                            : 'Nenhuma patologia registrada.',
                        style: Theme.of(context).textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      amb.semPatologias
                          ? OutlinedButton.icon(
                              onPressed: () => _semPatologias(false),
                              icon: const Icon(Icons.undo),
                              label: const Text('Desmarcar'))
                          : FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(minimumSize: const Size(0, 56)),
                              onPressed: () => _semPatologias(true),
                              icon: const Icon(Icons.check_circle, color: Colors.green),
                              label: const Text('Inspecionado sem patologias aparentes')),
                    ]),
                  ),
                )
              : largura
                  ? GridView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 520, mainAxisExtent: 132, crossAxisSpacing: 8, mainAxisSpacing: 8),
                      itemCount: itens.length,
                      itemBuilder: (_, i) => _CartaoItem(itens[i], i + 1, () => _editar(itens[i])),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 96),
                      itemCount: itens.length,
                      itemBuilder: (_, i) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: SizedBox(height: 124, child: _CartaoItem(itens[i], i + 1, () => _editar(itens[i]))),
                      ),
                    ),
    );
  }
}

class _CartaoItem extends StatelessWidget {
  final Item it;
  final int n;
  final VoidCallback onTap;
  const _CartaoItem(this.it, this.n, this.onTap);

  @override
  Widget build(BuildContext context) {
    final locais = [if (it.piso) 'Piso', if (it.parede) 'Parede', if (it.teto) 'Teto'].join(' · ');
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        child: Row(children: [
          SizedBox(
            width: 116,
            height: double.infinity,
            child: it.fotos.isEmpty
                ? Container(color: Colors.black12, child: const Icon(Icons.no_photography, color: Colors.grey))
                : Stack(fit: StackFit.expand, children: [
                    Image.file(File(it.fotos.first.caminho), fit: BoxFit.cover, cacheWidth: 300),
                    if (it.fotos.length > 1)
                      Positioned(
                        right: 4,
                        bottom: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
                          child: Text('${it.fotos.length}', style: const TextStyle(color: Colors.white)),
                        ),
                      ),
                  ]),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  it.descricao.isEmpty ? '(sem descrição)' : it.descricao,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                ),
                const Spacer(),
                Text(
                  [
                    if (locais.isNotEmpty) locais,
                    if (it.criticidade.isNotEmpty) it.criticidade,
                    if (it.prazo.isNotEmpty) it.prazo,
                  ].join(' · '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (it.incompleto)
                  Row(children: [
                    const Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 16),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text('Falta: ${it.faltando.join(', ')}',
                          style: const TextStyle(color: Colors.orange, fontSize: 12),
                          overflow: TextOverflow.ellipsis),
                    ),
                  ]),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
