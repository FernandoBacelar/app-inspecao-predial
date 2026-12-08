import 'package:flutter/material.dart';

import '../db.dart';
import '../tema.dart';
import 'gerar.dart';

/// Abre a tela para escolher o que entra no relatório (tudo, áreas ou
/// ambientes soltos) e em que formato (PDF e/ou Excel).
/// Com [areaId], a tela já abre com essa área marcada.
Future<void> abrirRelatorio(BuildContext context, {required int obraId, int? areaId}) async {
  final areas = await Db.i.areas(obraId);
  final grupos = <_Grupo>[];
  for (final a in areas) {
    grupos.add(_Grupo(a, await Db.i.ambientes(a.id)));
  }
  if (!context.mounted) return;
  await Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => _SelecaoTela(obraId: obraId, grupos: grupos, areaInicial: areaId)),
  );
}

class _Grupo {
  final Area area;
  final List<Ambiente> ambientes;
  _Grupo(this.area, this.ambientes);
}

class _SelecaoTela extends StatefulWidget {
  final int obraId;
  final List<_Grupo> grupos;
  final int? areaInicial;
  const _SelecaoTela({required this.obraId, required this.grupos, this.areaInicial});

  @override
  State<_SelecaoTela> createState() => _SelecaoTelaState();
}

class _SelecaoTelaState extends State<_SelecaoTela> {
  /// Ambientes marcados, por área.
  final Map<int, Set<int>> _marcados = {};
  bool _pdf = true;
  bool _excel = false;
  bool _gerando = false;

  @override
  void initState() {
    super.initState();
    for (final g in widget.grupos) {
      final entra = widget.areaInicial == null || widget.areaInicial == g.area.id;
      _marcados[g.area.id] = entra ? {for (final a in g.ambientes) a.id} : <int>{};
    }
  }

  int get _total => widget.grupos.fold(0, (s, g) => s + g.ambientes.length);
  int get _qtdMarcados => _marcados.values.fold(0, (s, m) => s + m.length);

  bool? _estado(int marcados, int total) => marcados == 0 ? false : (marcados == total ? true : null);

  void _marcarTudo(bool v) => setState(() {
        for (final g in widget.grupos) {
          _marcados[g.area.id] = v ? {for (final a in g.ambientes) a.id} : <int>{};
        }
      });

  void _marcarArea(_Grupo g, bool v) =>
      setState(() => _marcados[g.area.id] = v ? {for (final a in g.ambientes) a.id} : <int>{});

  Future<void> _gerar() async {
    final selecao = <int, Set<int>>{
      for (final g in widget.grupos)
        if (_marcados[g.area.id]!.isNotEmpty) g.area.id: _marcados[g.area.id]!,
    };
    final tudo = _qtdMarcados == _total;
    String rotulo;
    if (tudo) {
      rotulo = 'Completo';
    } else if (selecao.length == 1) {
      final g = widget.grupos.firstWhere((g) => g.area.id == selecao.keys.first);
      final ids = selecao.values.first;
      rotulo = ids.length == g.ambientes.length
          ? g.area.nome
          : (ids.length == 1
              ? '${g.area.nome} - ${g.ambientes.firstWhere((a) => a.id == ids.first).nome}'
              : '${g.area.nome} - parcial');
    } else {
      rotulo = 'Parcial';
    }
    setState(() => _gerando = true);
    try {
      await gerarRelatorio(context, obraId: widget.obraId, selecao: selecao, rotulo: rotulo, pdf: _pdf, excel: _excel);
    } finally {
      if (mounted) setState(() => _gerando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final podeGerar = _qtdMarcados > 0 && (_pdf || _excel) && !_gerando;
    return Scaffold(
      appBar: AppBar(title: const Text('Relatório')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        children: [
          Card(
            child: CheckboxListTile(
              tristate: true,
              value: _estado(_qtdMarcados, _total),
              onChanged: (_) => _marcarTudo(_qtdMarcados != _total),
              title: const Text('Relatório completo', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('$_qtdMarcados de $_total ambiente(s) marcados'),
              secondary: const Icon(Icons.apartment_rounded, color: Cores.marinho),
            ),
          ),
          const SizedBox(height: 6),
          for (final g in widget.grupos) _area(g, cs),
          const SizedBox(height: 16),
          Text('FORMATO', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilterChip(
              avatar: const Icon(Icons.picture_as_pdf_outlined, size: 18),
              label: const Text('PDF (lista + fotos)'),
              selected: _pdf,
              onSelected: (v) => setState(() => _pdf = v),
            ),
            FilterChip(
              avatar: const Icon(Icons.table_chart_outlined, size: 18),
              label: const Text('Excel (só a lista)'),
              selected: _excel,
              onSelected: (v) => setState(() => _excel = v),
            ),
          ]),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: podeGerar ? _gerar : null,
            icon: _gerando
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.description_outlined),
            label: Text(_qtdMarcados == 0 ? 'Marque o que entra no relatório' : 'Gerar relatório'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          ),
        ),
      ),
    );
  }

  Widget _area(_Grupo g, ColorScheme cs) {
    final m = _marcados[g.area.id]!;
    final n = g.ambientes.length;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        initiallyExpanded: widget.areaInicial == g.area.id,
        leading: Checkbox(
          tristate: true,
          value: n == 0 ? false : _estado(m.length, n),
          onChanged: n == 0 ? null : (_) => _marcarArea(g, m.length != n),
        ),
        title: Text(g.area.nome, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(n == 0 ? 'Sem ambientes' : '${m.length} de $n ambiente(s)'),
        children: [
          for (final a in g.ambientes)
            CheckboxListTile(
              dense: true,
              contentPadding: const EdgeInsets.only(left: 32, right: 16),
              value: m.contains(a.id),
              onChanged: (v) => setState(() => v == true ? m.add(a.id) : m.remove(a.id)),
              title: Text(a.nome),
              subtitle: Text(switch (a.status) {
                StatusAmbiente.naoInspecionado => 'Não inspecionado (fica fora)',
                StatusAmbiente.semPatologia => 'Sem patologias',
                _ => '${a.qtdItens} patologia(s)',
              }, style: TextStyle(color: a.status == StatusAmbiente.naoInspecionado ? Cores.ambar : cs.onSurfaceVariant)),
            ),
        ],
      ),
    );
  }
}
