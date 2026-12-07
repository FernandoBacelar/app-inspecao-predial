import 'package:flutter/material.dart';

import '../db.dart';
import '../tema.dart';
import '../widgets/comum.dart';
import 'areas.dart';
import 'ia_config.dart';
import 'sincronia.dart';

class ObrasScreen extends StatefulWidget {
  const ObrasScreen({super.key});

  @override
  State<ObrasScreen> createState() => _ObrasScreenState();
}

class _ObrasScreenState extends State<ObrasScreen> {
  List<Obra>? _obras;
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
    final o = await Db.i.obras();
    final r = await Db.i.resumoObras();
    if (mounted) {
      setState(() {
        _obras = o;
        _resumos = r;
      });
    }
  }

  Future<void> _abrir(int id) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => AreasScreen(obraId: id)));
    _carregar();
  }

  Future<void> _nova() async {
    final nome = await pedirNome(context, titulo: 'Nova obra / condomínio', icone: Icons.apartment);
    if (nome == null) return;
    final id = await Db.i.criarObra(nome);
    await _abrir(id);
  }

  Future<void> _menu(Obra o) async {
    final acao = await menuOpcoes(context, o.nome, const [
      OpcaoMenu('ren', Icons.edit_outlined, 'Renomear'),
      OpcaoMenu('del', Icons.delete_outline, 'Excluir obra', cor: Cores.vermelho),
    ]);
    if (acao == 'ren') {
      final nome = await pedirNome(context, titulo: 'Renomear obra', inicial: o.nome);
      if (nome != null) await Db.i.renomearObra(o.id, nome);
    } else if (acao == 'del') {
      if (await confirmar(context, 'Excluir "${o.nome}"?',
          'Todas as áreas, ambientes, patologias e FOTOS desta obra serão apagadas do celular.')) {
        await Db.i.excluirObra(o.id);
      }
    }
    _carregar();
  }

  String _saudacao() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Bom dia';
    if (h < 18) return 'Boa tarde';
    return 'Boa noite';
  }

  @override
  Widget build(BuildContext context) {
    final obras = _obras;
    final total = _resumos.values.fold(const Resumo(), (a, b) => a + b);

    return PaginaPainel(
      tituloBarra: 'Inspeção IA',
      onRefresh: _carregar,
      acoes: const [BotaoIA(), BotaoSincronia()],
      fab: FloatingActionButton.extended(
        onPressed: _nova,
        icon: const Icon(Icons.add_business_rounded),
        label: const Text('Nova obra'),
      ),
      painel: Painel(
        sobretitulo: '${_saudacao()}, Eng. Fernando',
        titulo: 'Suas vistorias',
        subtitulo: obras == null
            ? null
            : obras.isEmpty
                ? 'Comece cadastrando a primeira obra.'
                : '${obras.length} obra(s) · ${total.fotos} foto(s) registradas',
        indicadores: [
          Indicador(Icons.report_outlined, '${total.itens}', 'Patologias'),
          Indicador(Icons.local_fire_department_outlined, '${total.criticas}', 'Críticas',
              destaque: total.criticas > 0 ? const Color(0xFFFF8A80) : null),
          Indicador(Icons.pending_actions_outlined, '${total.incompletos}', 'Pendentes',
              destaque: total.incompletos > 0 ? Cores.ambar : null),
        ],
      ),
      slivers: [
        if (obras == null)
          const SliverFillRemaining(child: Center(child: CircularProgressIndicator()))
        else if (obras.isEmpty)
          const SliverToBoxAdapter(
            child: Vazio(Icons.apartment_rounded, 'Nenhuma obra ainda',
                'Toque em "Nova obra" para cadastrar o condomínio\nque você vai vistoriar.'),
          )
        else ...[
          const SliverToBoxAdapter(child: TituloSecao('Obras')),
          ListaCartoes(
            quantidade: obras.length,
            alturaGrade: 160,
            item: (i) {
              final o = obras[i];
              final r = _resumos[o.id] ?? const Resumo();
              return CartaoEntrada(
                icone: Icons.apartment_rounded,
                cor: Cores.marinhoClaro,
                titulo: o.nome,
                subtitulo: '${r.areas} área(s) · ${r.ambientes} ambiente(s) · desde ${dataCurta(o.criadoEm)}',
                etiquetas: [
                  if (r.itens > 0) Etiqueta('${r.itens} patologia(s)', Cores.marinhoClaro, icone: Icons.report_outlined),
                  if (r.criticas > 0) Etiqueta('${r.criticas} crítica(s)', Cores.vermelho, icone: Icons.local_fire_department),
                  if (r.incompletos > 0) Etiqueta('${r.incompletos} pendente(s)', Cores.ambar, icone: Icons.pending_actions),
                  if (r.ambientes > 0 && r.progresso >= 1)
                    const Etiqueta('Vistoria concluída', Cores.verde, icone: Icons.verified),
                ],
                progresso: r.ambientes == 0 ? null : r.progresso,
                onTap: () => _abrir(o.id),
                onMenu: () => _menu(o),
              );
            },
          ),
        ],
      ],
    );
  }
}
