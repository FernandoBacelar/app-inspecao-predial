import 'package:flutter/material.dart';

import '../db.dart';
import '../report/selecao.dart';
import '../tema.dart';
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
  Obra? _obra;
  List<Ambiente>? _ambs;
  Resumo? _resumo;

  @override
  void initState() {
    super.initState();
    _carregar();
    Db.i.mudancasRemotas.addListener(_recarregar);
  }

  void _recarregar() => _carregar();

  @override
  void dispose() {
    Db.i.mudancasRemotas.removeListener(_recarregar);
    super.dispose();
  }

  Future<void> _carregar() async {
    final a = await Db.i.area(widget.areaId);
    final o = await Db.i.obra(a.obraId);
    final l = await Db.i.ambientes(widget.areaId);
    final r = (await Db.i.resumoAreas(a.obraId))[a.id];
    if (mounted) {
      setState(() {
        _resumo = r;
        _area = a;
        _obra = o;
        _ambs = l;
      });
    }
  }

  Future<void> _novo() async {
    final usados = await Db.i.nomesUsados('ambientes');
    final sug = {...usados, ...sugestoesAmbiente}.take(30).toList();
    final nome = await pedirNome(context, titulo: 'Novo ambiente', sugestoes: sug, icone: Icons.meeting_room_outlined);
    if (nome == null) return;
    final id = await Db.i.criarAmbiente(widget.areaId, nome);
    await _abrir(id);
  }

  Future<void> _abrir(int id) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => AmbienteScreen(ambienteId: id)));
    _carregar();
  }

  Future<void> _menu(Ambiente a) async {
    final acao = await menuOpcoes(context, a.nome, [
      if (a.qtdItens == 0)
        OpcaoMenu('sem', a.semPatologias ? Icons.undo_rounded : Icons.verified_rounded,
            a.semPatologias ? 'Desmarcar "sem patologias"' : 'Inspecionado sem patologias aparentes',
            cor: Cores.verde),
      const OpcaoMenu('ren', Icons.edit_outlined, 'Renomear'),
      const OpcaoMenu('del', Icons.delete_outline, 'Excluir ambiente', cor: Cores.vermelho),
    ]);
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
        StatusAmbiente.naoInspecionado => 'Toque para inspecionar',
        StatusAmbiente.semPatologia => 'Inspecionado sem patologias aparentes',
        StatusAmbiente.comPatologia => '${a.qtdItens} patologia(s) registrada(s)',
        StatusAmbiente.incompleto => '${a.qtdItens} patologia(s) registrada(s)',
      };

  @override
  Widget build(BuildContext context) {
    final ambs = _ambs;
    final area = _area;
    final total = ambs?.length ?? 0;
    final feitos = ambs?.where((a) => a.status != StatusAmbiente.naoInspecionado).length ?? 0;
    final itens = ambs?.fold<int>(0, (s, a) => s + a.qtdItens) ?? 0;
    final pend = ambs?.fold<int>(0, (s, a) => s + a.qtdIncompletos) ?? 0;

    return PaginaPainel(
      tituloBarra: 'Área vistoriada',
      onRefresh: _carregar,
      acoes: [
        IconButton(
          tooltip: 'Relatório (PDF / Excel)',
          icon: const Icon(Icons.picture_as_pdf_outlined),
          onPressed: area == null ? null : () => abrirRelatorio(context, obraId: area.obraId, areaId: area.id),
        ),
      ],
      fab: FloatingActionButton.extended(
        onPressed: _novo,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Novo ambiente'),
      ),
      painel: Painel(
        sobretitulo: _obra?.nome,
        titulo: area?.nome ?? '',
        subtitulo: area == null || _resumo?.inicio == null ? null : 'Vistoria ${periodoTexto(_resumo!.inicio, _resumo!.fim)}',
        progresso: total == 0 ? null : feitos / total,
        rotuloProgresso: '$feitos/$total inspecionados',
        indicadores: [
          Indicador(Icons.meeting_room_outlined, '$total', 'Ambientes'),
          Indicador(Icons.report_outlined, '$itens', 'Patologias'),
          Indicador(Icons.pending_actions_outlined, '$pend', 'Pendentes', destaque: pend > 0 ? Cores.ambar : null),
        ],
      ),
      slivers: [
        if (ambs == null)
          const SliverFillRemaining(child: Center(child: CircularProgressIndicator()))
        else if (ambs.isEmpty)
          const SliverToBoxAdapter(
            child: Vazio(Icons.meeting_room_outlined, 'Nenhum ambiente',
                'Cadastre os ambientes desta área.\nEx.: Sala de estar/jantar, Cozinha, Casa de bombas.'),
          )
        else ...[
          const SliverToBoxAdapter(child: TituloSecao('Ambientes')),
          ListaCartoes(
            quantidade: ambs.length,
            alturaGrade: 130,
            item: (i) {
              final a = ambs[i];
              final (icone, cor, rotulo) = infoStatus(a.status);
              return CartaoEntrada(
                icone: icone,
                cor: cor,
                titulo: a.nome,
                subtitulo: _subtitulo(a),
                etiquetas: [
                  Etiqueta(rotulo, cor),
                  if (a.qtdIncompletos > 0)
                    Etiqueta('${a.qtdIncompletos} a completar', Cores.ambar, icone: Icons.edit_note_rounded),
                ],
                onTap: () => _abrir(a.id),
                onMenu: () => _menu(a),
              );
            },
          ),
        ],
      ],
    );
  }
}
