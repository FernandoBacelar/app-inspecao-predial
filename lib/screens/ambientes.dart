import 'package:flutter/material.dart';

import '../db.dart';
import '../report/gerar.dart';
import '../widgets/comum.dart';
import 'ambiente.dart';

const sugestoesAmbiente = [
  'Sala de estar/jantar', 'Cozinha', 'Área de serviço', 'Varanda', 'Suíte',
  'Quarto', 'Banheiro social', 'BWC suíte', 'Circulação', 'Hall elevadores',
  'Casa de bombas', 'Estacionamento', 'Escada', 'Cisterna', 'Gerador',
];

class AmbientesScreen extends StatefulWidget {
  final int areaId;
  const AmbientesScreen({super.key, required this.areaId});

  @override
  State<AmbientesScreen> createState() => _AmbientesScreenState();
}

class _AmbientesScreenState extends State<AmbientesScreen> {
  Area? _area;
  List<Ambiente>? _ambs;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final a = await Db.i.area(widget.areaId);
    final l = await Db.i.ambientes(widget.areaId);
    if (mounted) setState(() {
      _area = a;
      _ambs = l;
    });
  }

  Future<void> _novo() async {
    final usados = await Db.i.nomesUsados('ambientes');
    final sug = {...usados, ...sugestoesAmbiente}.take(30).toList();
    final nome = await pedirNome(context, titulo: 'Novo ambiente', sugestoes: sug);
    if (nome == null) return;
    final id = await Db.i.criarAmbiente(widget.areaId, nome);
    await _abrir(id);
  }

  Future<void> _abrir(int id) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => AmbienteScreen(ambienteId: id)));
    _carregar();
  }

  Future<void> _menu(Ambiente a) async {
    final acao = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(a.nome, style: const TextStyle(fontWeight: FontWeight.bold))),
          if (a.qtdItens == 0)
            SwitchListTile(
              secondary: const Icon(Icons.check_circle, color: Colors.green),
              title: const Text('Inspecionado sem patologias aparentes'),
              value: a.semPatologias,
              onChanged: (_) => Navigator.pop(ctx, 'sem'),
            ),
          ListTile(leading: const Icon(Icons.edit), title: const Text('Renomear'), onTap: () => Navigator.pop(ctx, 'ren')),
          ListTile(leading: const Icon(Icons.delete, color: Colors.red), title: const Text('Excluir ambiente'), onTap: () => Navigator.pop(ctx, 'del')),
        ]),
      ),
    );
    switch (acao) {
      case 'sem':
        await Db.i.atualizarAmbiente(a.id, semPatologias: !a.semPatologias);
      case 'ren':
        final nome = await pedirNome(context, titulo: 'Renomear ambiente', inicial: a.nome);
        if (nome != null) await Db.i.atualizarAmbiente(a.id, nome: nome);
      case 'del':
        if (await confirmar(context, 'Excluir "${a.nome}"?',
            'As patologias e FOTOS deste ambiente serão apagadas do celular.')) {
          await Db.i.excluirAmbiente(a.id);
        }
    }
    _carregar();
  }

  String _subtitulo(Ambiente a) => switch (a.status) {
        StatusAmbiente.naoInspecionado => 'Ainda não inspecionado',
        StatusAmbiente.semPatologia => 'Sem patologias aparentes',
        StatusAmbiente.comPatologia => '${a.qtdItens} patologia(s)',
        StatusAmbiente.incompleto => '${a.qtdItens} patologia(s) · ${a.qtdIncompletos} incompleta(s)',
      };

  @override
  Widget build(BuildContext context) {
    final ambs = _ambs;
    final area = _area;
    return Scaffold(
      appBar: AppBar(
        title: Text(area?.nome ?? ''),
        actions: [
          IconButton(
            tooltip: 'Relatório desta área',
            icon: const Icon(Icons.picture_as_pdf),
            onPressed: area == null
                ? null
                : () => gerarRelatorio(context, obraId: area.obraId, areaIds: [area.id]),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _novo,
        icon: const Icon(Icons.add),
        label: const Text('Novo ambiente'),
      ),
      body: ambs == null
          ? const Center(child: CircularProgressIndicator())
          : ambs.isEmpty
              ? const Vazio(Icons.meeting_room, 'Nenhum ambiente.\nEx.: Sala de estar/jantar, Cozinha, Casa de bombas.')
              : ListView.separated(
                  padding: const EdgeInsets.only(bottom: 96),
                  itemCount: ambs.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final a = ambs[i];
                    return ListTile(
                      minVerticalPadding: 14,
                      leading: StatusIcone(a.status),
                      title: Text(a.nome, style: const TextStyle(fontSize: 18)),
                      subtitle: Text(_subtitulo(a)),
                      trailing: IconButton(icon: const Icon(Icons.more_vert), onPressed: () => _menu(a)),
                      onTap: () => _abrir(a.id),
                      onLongPress: () => _menu(a),
                    );
                  },
                ),
    );
  }
}
