import 'package:flutter/material.dart';

import '../db.dart';
import '../report/selecao.dart';
import '../tema.dart';
import '../widgets/comum.dart';
import 'ambientes.dart';
import 'parecer.dart';
import 'reinspecao.dart';
import 'revisao_ia.dart';

const sugestoesArea = [
  'Térreo', 'Subsolo 01', 'Subsolo 02', 'Coberta', 'Mezanino', 'Pavimento tipo',
  'Fachada', 'Área de lazer', 'Apartamento ',
];

IconData iconeArea(String nome) {
  final n = nome.toLowerCase();
  if (n.contains('apart')) return Icons.door_front_door_outlined;
  if (n.contains('subsolo') || n.contains('garagem')) return Icons.local_parking_rounded;
  if (n.contains('cobert') || n.contains('telhad')) return Icons.roofing_rounded;
  if (n.contains('fachada')) return Icons.business_rounded;
  if (n.contains('lazer') || n.contains('piscina')) return Icons.pool_rounded;
  if (n.contains('térreo') || n.contains('terreo')) return Icons.foundation_rounded;
  return Icons.layers_rounded;
}

class AreasScreen extends StatefulWidget {
  final int obraId;
  const AreasScreen({super.key, required this.obraId});

  @override
  State<AreasScreen> createState() => _AreasScreenState();
}

class _AreasScreenState extends State<AreasScreen> {
  Obra? _obra;
  List<Area>? _areas;
  Map<int, Resumo> _resumos = {};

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
    final Obra o;
    final List<Area> a;
    final Map<int, Resumo> r;
    try {
      o = await Db.i.obra(widget.obraId);
      a = await Db.i.areas(widget.obraId);
      r = await Db.i.resumoAreas(widget.obraId);
    } catch (e) {
      if (mounted) {
        setState(() => _areas ??= []);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro ao carregar a obra: $e')));
      }
      return;
    }
    if (mounted) {
      setState(() {
        _obra = o;
        _areas = a;
        _resumos = r;
      });
    }
  }

  Future<void> _abrir(int id) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => AmbientesScreen(areaId: id)));
    _carregar();
  }

  Future<void> _nova() async {
    final usados = await Db.i.nomesUsados('areas');
    final sug = {...sugestoesArea, ...usados}.toList();
    final nome = await pedirNome(context, titulo: 'Nova área vistoriada', sugestoes: sug, icone: Icons.layers_rounded);
    if (nome == null) return;
    final id = await Db.i.criarArea(widget.obraId, nome);
    await _abrir(id);
  }

  Future<void> _menu(Area a) async {
    final acao = await menuOpcoes(context, a.nome, [
      const OpcaoMenu('pdf', Icons.picture_as_pdf_outlined, 'Gerar relatório desta área'),
      const OpcaoMenu('ia', Icons.auto_awesome_outlined, 'Revisar esta área com IA'),
      OpcaoMenu('parecer', Icons.rate_review_outlined, 'Parecer da área (conclusão)',
          detalhe: a.parecer.trim().isEmpty ? 'vazio' : 'preenchido'),
      const OpcaoMenu('ren', Icons.edit_outlined, 'Renomear'),
      const OpcaoMenu('del', Icons.delete_outline, 'Excluir área', cor: Cores.vermelho),
    ]);
    switch (acao) {
      case 'ren':
        final nome = await pedirNome(context, titulo: 'Renomear área', inicial: a.nome);
        if (nome != null) await Db.i.atualizarArea(a.id, nome: nome);
      case 'pdf':
        await abrirRelatorio(context, obraId: widget.obraId, areaId: a.id);
      case 'ia':
        await Navigator.push(context,
            MaterialPageRoute(builder: (_) => RevisaoIAScreen(obraId: widget.obraId, areaIds: [a.id])));
      case 'parecer':
        await Navigator.push(context, MaterialPageRoute(builder: (_) => ParecerScreen(areaId: a.id)));
      case 'del':
        if (await confirmar(context, 'Excluir "${a.nome}"?',
            'Todos os ambientes, patologias e FOTOS desta área serão apagados do celular.')) {
          await Db.i.excluirArea(a);
        }
    }
    _carregar();
  }

  void _relatorioObra() {
    final areas = _areas;
    if (areas == null || areas.isEmpty) return;
    abrirRelatorio(context, obraId: widget.obraId);
  }

  @override
  Widget build(BuildContext context) {
    final areas = _areas;
    final total = _resumos.values.fold(const Resumo(), (a, b) => a + b);
    final temAreas = areas != null && areas.isNotEmpty;

    return PaginaPainel(
      tituloBarra: 'Obra',
      onRefresh: _carregar,
      acoes: [
        IconButton(
          tooltip: 'Revisar a obra com IA',
          icon: const Icon(Icons.auto_awesome_rounded),
          onPressed: temAreas
              ? () async {
                  await Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) =>
                              RevisaoIAScreen(obraId: widget.obraId, areaIds: [for (final a in areas) a.id])));
                  _carregar();
                }
              : null,
        ),
        IconButton(
          tooltip: 'Relatório (PDF / Excel)',
          icon: const Icon(Icons.picture_as_pdf_outlined),
          onPressed: temAreas ? _relatorioObra : null,
        ),
      ],
      fab: FloatingActionButton.extended(
        onPressed: _nova,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Nova área'),
      ),
      painel: Painel(
        sobretitulo: 'Imóvel',
        titulo: _obra?.nome ?? '',
        subtitulo: '${total.areas} área(s) · ${total.ambientes} ambiente(s) · ${total.fotos} foto(s)'
            '${total.inicio == null ? '' : ' · Vistoria ${periodoTexto(total.inicio, total.fim)}'}',
        progresso: total.ambientes == 0 ? null : total.progresso,
        rotuloProgresso: '${total.inspecionados}/${total.ambientes} inspecionados',
        indicadores: [
          Indicador(Icons.report_outlined, '${total.itens}', 'Patologias'),
          Indicador(Icons.local_fire_department_outlined, '${total.criticas}', 'Críticas',
              destaque: total.criticas > 0 ? const Color(0xFFFF8A80) : null),
          Indicador(Icons.pending_actions_outlined, '${total.incompletos}', 'Pendentes',
              destaque: total.incompletos > 0 ? Cores.ambar : null),
        ],
      ),
      slivers: [
        if (areas == null)
          const SliverFillRemaining(child: Center(child: CircularProgressIndicator()))
        else if (areas.isEmpty)
          const SliverToBoxAdapter(
            child: Vazio(Icons.layers_rounded, 'Nenhuma área vistoriada',
                'Cadastre as áreas da obra.\nEx.: Apartamento 1001, Subsolo 02, Térreo, Coberta.'),
          )
        else ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: _BotaoRelatorio(onTap: _relatorioObra),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: _BotaoRelatorio(
                icone: Icons.fact_check_rounded,
                cor: Cores.verde,
                titulo: 'Reinspeção',
                texto: 'Voltar ao imóvel e conferir o que foi corrigido',
                onTap: () async {
                  await Navigator.push(
                      context, MaterialPageRoute(builder: (_) => ReinspecoesScreen(obraId: widget.obraId)));
                  _carregar();
                },
              ),
            ),
          ),
          const SliverToBoxAdapter(child: TituloSecao('Áreas vistoriadas')),
          ListaCartoes(
            quantidade: areas.length,
            alturaGrade: 160,
            item: (i) {
              final a = areas[i];
              final r = _resumos[a.id] ?? const Resumo();
              final concluida = r.ambientes > 0 && r.progresso >= 1;
              return CartaoEntrada(
                icone: iconeArea(a.nome),
                cor: concluida ? Cores.verde : Cores.marinhoClaro,
                titulo: a.nome,
                subtitulo: '${r.inicio == null ? 'Sem fotos' : 'Vistoria ${periodoTexto(r.inicio, r.fim)}'}'
                    ' · ${r.inspecionados}/${r.ambientes} ambientes',
                etiquetas: [
                  if (r.itens > 0) Etiqueta('${r.itens} patologia(s)', Cores.marinhoClaro, icone: Icons.report_outlined),
                  if (r.criticas > 0) Etiqueta('${r.criticas} crítica(s)', Cores.vermelho, icone: Icons.local_fire_department),
                  if (r.incompletos > 0) Etiqueta('${r.incompletos} pendente(s)', Cores.ambar, icone: Icons.pending_actions),
                  if (concluida && r.itens == 0) const Etiqueta('Sem pontos a corrigir', Cores.verde, icone: Icons.verified),
                ],
                progresso: r.ambientes == 0 ? null : r.progresso,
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

class _BotaoRelatorio extends StatelessWidget {
  final VoidCallback onTap;
  final IconData icone;
  final Color cor;
  final String titulo;
  final String texto;
  const _BotaoRelatorio({
    required this.onTap,
    this.icone = Icons.picture_as_pdf_rounded,
    this.cor = Cores.vermelho,
    this.titulo = 'Relatório',
    this.texto = 'Escolher áreas ou ambientes e gerar PDF e/ou Excel',
  });

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              CaixaIcone(icone, cor, tamanho: 48),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(titulo, style: Theme.of(context).textTheme.titleMedium),
                  Text(texto,
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13)),
                ]),
              ),
              const Icon(Icons.arrow_forward_rounded),
            ]),
          ),
        ),
      );
}
