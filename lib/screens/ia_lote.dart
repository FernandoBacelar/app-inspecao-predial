import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../db.dart';
import '../ia/analise.dart' show maxFotosIA;
import '../ia/fila.dart';
import '../ia/gemini.dart';
import '../tema.dart';
import '../widgets/comum.dart';
import 'ia_conferencia.dart';
import 'ia_config.dart';

/// IA em várias patologias de uma vez: escolhe as fotos do ambiente e manda
/// todas para a fila. Cada patologia é analisada com as fotos marcadas dela
/// (até 3) e o ditado.
class IALoteScreen extends StatefulWidget {
  final int ambienteId;
  const IALoteScreen({super.key, required this.ambienteId});

  @override
  State<IALoteScreen> createState() => _IALoteScreenState();
}

class _IALoteScreenState extends State<IALoteScreen> {
  List<Item>? _itens;
  /// itemId -> fotos marcadas.
  final Map<int, Set<int>> _marcadas = {};
  /// Patologias sem foto marcadas para análise só pelo ditado.
  final Set<int> _soDitado = {};

  @override
  void initState() {
    super.initState();
    Db.i.itens(widget.ambienteId).then((l) {
      if (mounted) setState(() => _itens = l);
    });
  }

  bool _ocupado(Item it) {
    final s = FilaIA.i.pedido(it.id)?.situacao;
    return s == SituacaoIA.naFila || s == SituacaoIA.analisando;
  }

  Set<int> get _selecionadas => {
        for (final e in _marcadas.entries)
          if (e.value.isNotEmpty) e.key,
        ..._soDitado,
      };

  void _marcar(Iterable<Item> itens) {
    setState(() {
      _marcadas.clear();
      _soDitado.clear();
      for (final it in itens) {
        if (it.fotos.isNotEmpty) {
          _marcadas[it.id] = it.fotos.take(maxFotosIA).map((f) => f.id).toSet();
        } else if (it.descricao.trim().isNotEmpty) {
          _soDitado.add(it.id);
        }
      }
    });
  }

  void _alternarFoto(Item it, Foto f) {
    final s = _marcadas.putIfAbsent(it.id, () => <int>{});
    setState(() {
      if (s.contains(f.id)) {
        s.remove(f.id);
      } else if (s.length >= maxFotosIA) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('Até $maxFotosIA fotos por patologia.')));
      } else {
        s.add(f.id);
      }
    });
  }

  Future<void> _enviar() async {
    final itens = _itens!;
    final ids = _selecionadas;
    if (ids.isEmpty) return;
    await Gemini.i.carregar();
    if (!mounted) return;
    if (!Gemini.i.configurado) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => const IAConfigScreen()));
      if (!Gemini.i.configurado || !mounted) return;
    }
    for (final it in itens) {
      if (!ids.contains(it.id)) continue;
      // mantém a ordem das fotos do item
      final fotos = [for (final f in it.fotos) if (_marcadas[it.id]?.contains(f.id) ?? false) f.id];
      await FilaIA.i.enfileirar(it.id, fotos: fotos.isEmpty ? null : fotos);
    }
    unawaited(FilaIA.i.processar());
    if (!mounted) return;
    Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => ConferenciaIAScreen(ambienteId: widget.ambienteId)));
  }

  String _resumo(Item it, int n) {
    final d = it.descricao.trim().isEmpty ? '(sem descrição)' : it.descricao.trim();
    return '$n. ${d.length > 80 ? '${d.substring(0, 80)}…' : d}';
  }

  @override
  Widget build(BuildContext context) {
    final itens = _itens;
    final cs = Theme.of(context).colorScheme;
    final n = _selecionadas.length;
    return Scaffold(
      appBar: AppBar(title: const Text('IA em várias fotos')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Cores.roxo, minimumSize: const Size.fromHeight(54)),
            onPressed: n == 0 ? null : _enviar,
            icon: const Icon(Icons.auto_awesome_rounded),
            label: Text(n == 0 ? 'Marque as fotos' : 'Sugerir para $n patologia(s)', style: const TextStyle(fontSize: 16)),
          ),
        ),
      ),
      body: itens == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
              Text(
                'Toque nas fotos que a IA deve analisar (até $maxFotosIA por patologia). Cada patologia marcada '
                'recebe uma sugestão; nada é aplicado sem você conferir. Sem internet, os pedidos ficam na fila.',
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                ActionChip(
                  avatar: const Icon(Icons.select_all_rounded, size: 18),
                  label: const Text('Todas'),
                  onPressed: () => _marcar(itens),
                ),
                ActionChip(
                  avatar: const Icon(Icons.edit_note_rounded, size: 18),
                  label: const Text('Só incompletas'),
                  onPressed: () => _marcar(itens.where((i) => i.incompleto)),
                ),
                ActionChip(
                  avatar: const Icon(Icons.deselect_rounded, size: 18),
                  label: const Text('Nenhuma'),
                  onPressed: () => _marcar(const []),
                ),
              ]),
              const SizedBox(height: 12),
              for (var i = 0; i < itens.length; i++)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(
                          child: Text(_resumo(itens[i], i + 1),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600)),
                        ),
                        if (_ocupado(itens[i]))
                          const Etiqueta('Já na fila', Cores.roxo, icone: Icons.hourglass_top_rounded)
                        else if (FilaIA.i.pedido(itens[i].id)?.situacao == SituacaoIA.pronta)
                          const Etiqueta('Tem sugestão', Cores.roxo, icone: Icons.auto_awesome_rounded)
                        else if (itens[i].incompleto)
                          const Etiqueta('Incompleta', Cores.ambar),
                      ]),
                      const SizedBox(height: 10),
                      if (itens[i].fotos.isEmpty)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          value: _soDitado.contains(itens[i].id),
                          onChanged: itens[i].descricao.trim().isEmpty
                              ? null
                              : (v) => setState(() => v == true
                                  ? _soDitado.add(itens[i].id)
                                  : _soDitado.remove(itens[i].id)),
                          title: Text(itens[i].descricao.trim().isEmpty
                              ? 'Sem foto e sem descrição'
                              : 'Sem foto — usar só a descrição'),
                        )
                      else
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          for (final f in itens[i].fotos) _miniatura(itens[i], f),
                        ]),
                    ]),
                  ),
                ),
            ]),
    );
  }

  Widget _miniatura(Item it, Foto f) {
    final marcada = _marcadas[it.id]?.contains(f.id) ?? false;
    return GestureDetector(
      onTap: () => _alternarFoto(it, f),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: marcada ? Cores.roxo : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(13),
          child: Stack(children: [
            File(f.caminho).existsSync()
                ? Image.file(File(f.caminho), width: 104, height: 104, fit: BoxFit.cover, cacheWidth: 300)
                : Container(
                    width: 104,
                    height: 104,
                    color: Colors.black26,
                    child: const Icon(Icons.cloud_download_outlined),
                  ),
            if (!marcada) Positioned.fill(child: Container(color: Colors.black.withValues(alpha: 0.25))),
            Positioned(
              right: 6,
              top: 6,
              child: Icon(marcada ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                  color: Colors.white, size: 24),
            ),
            Positioned(
              left: 6,
              bottom: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                child: Text('Nº ${f.numero}', style: const TextStyle(color: Colors.white, fontSize: 11)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
