import 'package:flutter/material.dart';

import '../db.dart';
import '../report/gerar.dart';
import '../widgets/comum.dart';
import 'ambientes.dart';

const sugestoesArea = [
  'Térreo', 'Subsolo 01', 'Subsolo 02', 'Coberta', 'Mezanino', 'Pavimento tipo',
  'Fachada', 'Área de lazer', 'Apartamento ',
];

class AreasScreen extends StatefulWidget {
  final int obraId;
  const AreasScreen({super.key, required this.obraId});

  @override
  State<AreasScreen> createState() => _AreasScreenState();
}

class _AreasScreenState extends State<AreasScreen> {
  Obra? _obra;
  List<Area>? _areas;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final o = await Db.i.obra(widget.obraId);
    final a = await Db.i.areas(widget.obraId);
    if (mounted) setState(() {
      _obra = o;
      _areas = a;
    });
  }

  Future<void> _nova() async {
    final usados = await Db.i.nomesUsados('areas');
    final sug = {...sugestoesArea, ...usados}.toList();
    final nome = await pedirNome(context, titulo: 'Nova área vistoriada', sugestoes: sug);
    if (nome == null) return;
    final id = await Db.i.criarArea(widget.obraId, nome);
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => AmbientesScreen(areaId: id)));
    _carregar();
  }

  Future<void> _menu(Area a) async {
    final acao = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(a.nome, style: const TextStyle(fontWeight: FontWeight.bold))),
          ListTile(leading: const Icon(Icons.edit), title: const Text('Renomear'), onTap: () => Navigator.pop(ctx, 'ren')),
          ListTile(leading: const Icon(Icons.event), title: Text('Data da vistoria: ${dataCurta(a.data)}'), onTap: () => Navigator.pop(ctx, 'data')),
          ListTile(leading: const Icon(Icons.picture_as_pdf), title: const Text('Gerar relatório desta área'), onTap: () => Navigator.pop(ctx, 'pdf')),
          ListTile(leading: const Icon(Icons.delete, color: Colors.red), title: const Text('Excluir área'), onTap: () => Navigator.pop(ctx, 'del')),
        ]),
      ),
    );
    switch (acao) {
      case 'ren':
        final nome = await pedirNome(context, titulo: 'Renomear área', inicial: a.nome);
        if (nome != null) await Db.i.atualizarArea(a.id, nome: nome);
      case 'data':
        final d = await showDatePicker(
            context: context, initialDate: a.data, firstDate: DateTime(2015), lastDate: DateTime(2100));
        if (d != null) await Db.i.atualizarArea(a.id, data: d);
      case 'pdf':
        await gerarRelatorio(context, obraId: widget.obraId, areaIds: [a.id]);
      case 'del':
        if (await confirmar(context, 'Excluir "${a.nome}"?',
            'Todos os ambientes, patologias e FOTOS desta área serão apagados do celular.')) {
          await Db.i.excluirArea(a);
        }
    }
    _carregar();
  }

  @override
  Widget build(BuildContext context) {
    final areas = _areas;
    return Scaffold(
      appBar: AppBar(
        title: Text(_obra?.nome ?? ''),
        actions: [
          IconButton(
            tooltip: 'Relatório da obra inteira',
            icon: const Icon(Icons.picture_as_pdf),
            onPressed: (areas == null || areas.isEmpty)
                ? null
                : () => gerarRelatorio(context, obraId: widget.obraId, areaIds: [for (final a in areas) a.id]),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _nova,
        icon: const Icon(Icons.add),
        label: const Text('Nova área'),
      ),
      body: areas == null
          ? const Center(child: CircularProgressIndicator())
          : areas.isEmpty
              ? const Vazio(Icons.layers, 'Nenhuma área vistoriada.\nEx.: Apartamento 1001, Subsolo 02, Térreo, Coberta.')
              : ListView.separated(
                  padding: const EdgeInsets.only(bottom: 96),
                  itemCount: areas.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final a = areas[i];
                    return ListTile(
                      minVerticalPadding: 16,
                      leading: const Icon(Icons.layers, size: 30),
                      title: Text(a.nome, style: const TextStyle(fontSize: 18)),
                      subtitle: Text('Vistoria em ${dataCurta(a.data)}'),
                      trailing: IconButton(icon: const Icon(Icons.more_vert), onPressed: () => _menu(a)),
                      onTap: () async {
                        await Navigator.push(context, MaterialPageRoute(builder: (_) => AmbientesScreen(areaId: a.id)));
                        _carregar();
                      },
                      onLongPress: () => _menu(a),
                    );
                  },
                ),
    );
  }
}
