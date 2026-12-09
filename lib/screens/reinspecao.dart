import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../db.dart';
import '../ia/gemini.dart';
import '../ia/reinspecao.dart';
import '../report/gerar.dart';
import '../tema.dart';
import '../widgets/comum.dart';
import '../widgets/ditado.dart';
import '../widgets/foto_marcada.dart';
import 'ia_config.dart';

Color corSituacao(String s) => switch (s) {
      'Corrigida' => Cores.verde,
      'Parcial' => Cores.ambar,
      'Pendente' => Cores.vermelho,
      'Não verificada' => Cores.cinza,
      _ => Cores.cinza,
    };

IconData iconeSituacao(String s) => switch (s) {
      'Corrigida' => Icons.check_circle_rounded,
      'Parcial' => Icons.timelapse_rounded,
      'Pendente' => Icons.error_rounded,
      'Não verificada' => Icons.visibility_off_rounded,
      _ => Icons.radio_button_unchecked_rounded,
    };

// =====================================================================
// Lista de reinspeções da obra
// =====================================================================

class ReinspecoesScreen extends StatefulWidget {
  final int obraId;
  const ReinspecoesScreen({super.key, required this.obraId});

  @override
  State<ReinspecoesScreen> createState() => _ReinspecoesScreenState();
}

class _ReinspecoesScreenState extends State<ReinspecoesScreen> {
  Obra? _obra;
  List<Reinspecao>? _lista;
  Map<int, ResumoReinsp> _resumos = {};

  @override
  void initState() {
    super.initState();
    _carregar();
    Db.i.mudancasRemotas.addListener(_carregar);
  }

  @override
  void dispose() {
    Db.i.mudancasRemotas.removeListener(_carregar);
    super.dispose();
  }

  Future<void> _carregar() async {
    final o = await Db.i.obra(widget.obraId);
    final l = await Db.i.reinspecoes(widget.obraId);
    final r = await Db.i.resumoReinspecoes(widget.obraId);
    if (mounted) {
      setState(() {
        _obra = o;
        _lista = l;
        _resumos = r;
      });
    }
  }

  Future<void> _abrir(int id) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ReinspecaoScreen(reinspId: id)));
    _carregar();
  }

  Future<void> _nova() async {
    final n = (_lista?.length ?? 0) + 1;
    final hoje = DateTime.now();
    final nome = await pedirNome(context,
        titulo: 'Nova reinspeção',
        inicial: 'Reinspeção $n - ${meses[hoje.month - 1]}/${hoje.year}',
        icone: Icons.fact_check_outlined);
    if (nome == null || nome.trim().isEmpty) return;
    final id = await Db.i.criarReinspecao(widget.obraId, nome.trim());
    await _abrir(id);
  }

  Future<void> _menu(Reinspecao r) async {
    final acao = await menuOpcoes(context, r.nome, [
      const OpcaoMenu('pdf', Icons.picture_as_pdf_outlined, 'Relatório da reinspeção'),
      const OpcaoMenu('ren', Icons.edit_outlined, 'Renomear'),
      const OpcaoMenu('del', Icons.delete_outline, 'Excluir reinspeção', cor: Cores.vermelho),
    ]);
    if (!mounted) return;
    switch (acao) {
      case 'pdf':
        await pedirRelatorioReinspecao(context, r.id);
      case 'ren':
        final nome = await pedirNome(context, titulo: 'Renomear reinspeção', inicial: r.nome);
        if (nome != null && nome.trim().isNotEmpty) await Db.i.renomearReinspecao(r.id, nome.trim());
      case 'del':
        if (await confirmar(context, 'Excluir "${r.nome}"?',
            'As situações e as fotos desta reinspeção serão apagadas. A vistoria original não muda.')) {
          await Db.i.excluirReinspecao(r.id);
        }
    }
    _carregar();
  }

  @override
  Widget build(BuildContext context) {
    final lista = _lista;
    return PaginaPainel(
      tituloBarra: 'Reinspeções',
      onRefresh: _carregar,
      fab: FloatingActionButton.extended(
        onPressed: _nova,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Nova reinspeção'),
      ),
      painel: Painel(
        sobretitulo: 'Imóvel',
        titulo: _obra?.nome ?? '',
        subtitulo: 'Volte ao imóvel e confira patologia por patologia o que foi corrigido.',
      ),
      slivers: [
        if (lista == null)
          const SliverFillRemaining(child: Center(child: CircularProgressIndicator()))
        else if (lista.isEmpty)
          const SliverToBoxAdapter(
            child: Vazio(Icons.fact_check_outlined, 'Nenhuma reinspeção',
                'Toque em "Nova reinspeção" para conferir no local\no que já foi corrigido desde a vistoria.'),
          )
        else ...[
          const SliverToBoxAdapter(child: TituloSecao('Reinspeções')),
          ListaCartoes(
            quantidade: lista.length,
            alturaGrade: 160,
            item: (i) {
              final r = lista[i];
              final s = _resumos[r.id] ?? const ResumoReinsp(0, {}, null, null);
              final concluida = s.total > 0 && s.verificadas >= s.total;
              return CartaoEntrada(
                icone: Icons.fact_check_rounded,
                cor: concluida ? Cores.verde : Cores.marinhoClaro,
                titulo: r.nome,
                subtitulo: '${s.verificadas} de ${s.total} verificadas'
                    '${s.inicio == null ? '' : ' · ${periodoTexto(s.inicio, s.fim)}'}',
                etiquetas: [
                  for (final sit in situacoesReinsp)
                    if (s.qtd(sit) > 0) Etiqueta('${s.qtd(sit)} ${sit.toLowerCase()}', corSituacao(sit), icone: iconeSituacao(sit)),
                ],
                progresso: s.total == 0 ? null : s.verificadas / s.total,
                onTap: () => _abrir(r.id),
                onMenu: () => _menu(r),
              );
            },
          ),
        ],
      ],
    );
  }
}

// =====================================================================
// Uma reinspeção: visão geral, filtros e acesso ao modo guiado
// =====================================================================

enum _Filtro { todas, aVerificar, criticas, naoResolvidas }

class ReinspecaoScreen extends StatefulWidget {
  final int reinspId;
  const ReinspecaoScreen({super.key, required this.reinspId});

  @override
  State<ReinspecaoScreen> createState() => _ReinspecaoScreenState();
}

class _ReinspecaoScreenState extends State<ReinspecaoScreen> {
  Reinspecao? _r;
  List<EntradaReinsp>? _entradas;
  _Filtro _filtro = _Filtro.todas;

  @override
  void initState() {
    super.initState();
    _carregar();
    Db.i.mudancasRemotas.addListener(_carregar);
  }

  @override
  void dispose() {
    Db.i.mudancasRemotas.removeListener(_carregar);
    super.dispose();
  }

  Future<void> _carregar() async {
    final r = await Db.i.reinspecao(widget.reinspId);
    final e = await Db.i.entradasReinspecao(widget.reinspId);
    if (mounted) {
      setState(() {
        _r = r;
        _entradas = e;
      });
    }
  }

  List<EntradaReinsp> get _filtradas {
    final e = _entradas ?? const <EntradaReinsp>[];
    return switch (_filtro) {
      _Filtro.todas => e,
      _Filtro.aVerificar => e.where((x) => !x.verificada).toList(),
      _Filtro.criticas => e.where((x) => x.item.criticidade == 'Crítica').toList(),
      _Filtro.naoResolvidas => e.where((x) => x.situacao == 'Pendente' || x.situacao == 'Parcial').toList(),
    };
  }

  Future<void> _guia(List<EntradaReinsp> lista, int inicio) async {
    if (lista.isEmpty) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => GuiaReinspecaoScreen(reinspId: widget.reinspId, entradas: lista, inicio: inicio)),
    );
    _carregar();
  }

  @override
  Widget build(BuildContext context) {
    final e = _entradas;
    final lista = _filtradas;
    final total = e?.length ?? 0;
    final feitas = e?.where((x) => x.verificada).length ?? 0;
    int qtd(String s) => e?.where((x) => x.situacao == s).length ?? 0;
    final proxima = lista.indexWhere((x) => !x.verificada);

    return Scaffold(
      bottomNavigationBar: e == null || e.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54), backgroundColor: Cores.marinho),
                  onPressed: lista.isEmpty ? null : () => _guia(lista, proxima < 0 ? 0 : proxima),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(
                      feitas == 0 ? 'Começar a verificação' : (proxima < 0 ? 'Revisar' : 'Continuar a verificação'),
                      style: const TextStyle(fontSize: 16)),
                ),
              ),
            ),
      body: RefreshIndicator(
        onRefresh: _carregar,
        child: CustomScrollView(slivers: [
          SliverAppBar(
            pinned: true,
            title: const Text('Reinspeção'),
            actions: [
              IconButton(
                tooltip: 'Relatório da reinspeção (PDF / Excel)',
                icon: const Icon(Icons.picture_as_pdf_outlined),
                onPressed: e == null ? null : () => pedirRelatorioReinspecao(context, widget.reinspId),
              ),
            ],
          ),
          SliverToBoxAdapter(
            child: Painel(
              sobretitulo: 'Reinspeção',
              titulo: _r?.nome ?? '',
              progresso: total == 0 ? null : feitas / total,
              rotuloProgresso: '$feitas/$total verificadas',
              indicadores: [
                Indicador(Icons.check_circle_outline, '${qtd('Corrigida')}', 'Corrigidas'),
                Indicador(Icons.timelapse_rounded, '${qtd('Parcial')}', 'Parciais',
                    destaque: qtd('Parcial') > 0 ? Cores.ambar : null),
                Indicador(Icons.error_outline, '${qtd('Pendente')}', 'Pendentes',
                    destaque: qtd('Pendente') > 0 ? const Color(0xFFFF8A80) : null),
              ],
            ),
          ),
          SliverToBoxAdapter(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: Row(children: [
                for (final (f, nome) in [
                  (_Filtro.todas, 'Todas'),
                  (_Filtro.aVerificar, 'A verificar'),
                  (_Filtro.criticas, 'Críticas'),
                  (_Filtro.naoResolvidas, 'Pendentes e parciais'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(nome),
                      selected: _filtro == f,
                      onSelected: (_) => setState(() => _filtro = f),
                    ),
                  ),
              ]),
            ),
          ),
          if (e == null)
            const SliverFillRemaining(child: Center(child: CircularProgressIndicator()))
          else if (e.isEmpty)
            const SliverToBoxAdapter(
              child: Vazio(Icons.report_off_outlined, 'Nenhuma patologia na vistoria',
                  'A reinspeção confere as patologias registradas na vistoria desta obra.'),
            )
          else if (lista.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: Text('Nenhuma patologia neste filtro.')),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
              sliver: SliverList.builder(
                itemCount: lista.length,
                itemBuilder: (_, i) {
                  final x = lista[i];
                  final novoLocal = i == 0 || lista[i - 1].area != x.area || lista[i - 1].ambiente != x.ambiente;
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (novoLocal)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 14, 8, 6),
                        child: Text('${x.area} › ${x.ambiente}'.toUpperCase(),
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                                color: Theme.of(context).colorScheme.onSurfaceVariant)),
                      ),
                    _CartaoPatologia(x, onTap: () => _guia(lista, i)),
                  ]);
                },
              ),
            ),
        ]),
      ),
    );
  }
}

class _CartaoPatologia extends StatelessWidget {
  final EntradaReinsp e;
  final VoidCallback onTap;
  const _CartaoPatologia(this.e, {required this.onTap});

  @override
  Widget build(BuildContext context) {
    final it = e.item;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            SizedBox(
              width: 64,
              height: 64,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: it.fotos.isEmpty
                    ? const ColoredBox(color: Colors.black12, child: Icon(Icons.no_photography_outlined))
                    : FotoComMarcas(it.fotos.first, cacheWidth: 200),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(it.descricao.isEmpty ? '(sem descrição)' : it.descricao,
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  if (it.criticidade.isNotEmpty) Etiqueta.criticidade(it.criticidade),
                  if (e.fotosNovas.isNotEmpty)
                    Etiqueta('${e.fotosNovas.length} foto(s) nova(s)', Cores.marinhoClaro, icone: Icons.photo_camera_outlined),
                ]),
              ]),
            ),
            const SizedBox(width: 8),
            Column(children: [
              Icon(iconeSituacao(e.situacao), color: corSituacao(e.situacao), size: 28),
              const SizedBox(height: 2),
              Text(e.situacao.isEmpty ? 'A verificar' : e.situacao,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: corSituacao(e.situacao))),
            ]),
          ]),
        ),
      ),
    );
  }
}

// =====================================================================
// Modo guiado: uma patologia por vez
// =====================================================================

class GuiaReinspecaoScreen extends StatefulWidget {
  final int reinspId;
  final List<EntradaReinsp> entradas;
  final int inicio;
  const GuiaReinspecaoScreen({super.key, required this.reinspId, required this.entradas, required this.inicio});

  @override
  State<GuiaReinspecaoScreen> createState() => _GuiaReinspecaoScreenState();
}

class _GuiaReinspecaoScreenState extends State<GuiaReinspecaoScreen> {
  late int _i = widget.inicio;
  final _obs = TextEditingController();
  final _picker = ImagePicker();
  Timer? _timer;
  bool _ocupadoIA = false;
  SugestaoReinsp? _sugestao;
  static final _semCamera = Platform.isWindows;

  EntradaReinsp get _e => widget.entradas[_i];

  @override
  void initState() {
    super.initState();
    _obs.text = _e.observacao;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _gravarAgora();
    _obs.dispose();
    super.dispose();
  }

  Future<int> _registro() async => _e.reinspItemId ??= await Db.i.garantirReinspItem(widget.reinspId, _e.item.id);

  void _gravarAgora() {
    _timer?.cancel();
    final e = _e;
    if (e.reinspItemId == null && e.observacao == _obs.text) return;
    e.observacao = _obs.text.trim();
    final id = e.reinspItemId;
    if (id != null) {
      Db.i.salvarReinspItem(id, situacao: e.situacao, observacao: e.observacao);
    } else if (e.observacao.isNotEmpty) {
      _registro().then((id) => Db.i.salvarReinspItem(id, situacao: e.situacao, observacao: e.observacao));
    }
  }

  void _obsMudou() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 600), () async {
      final e = _e;
      e.observacao = _obs.text.trim();
      final id = await _registro();
      await Db.i.salvarReinspItem(id, situacao: e.situacao, observacao: e.observacao);
    });
  }

  Future<void> _situacao(String s) async {
    final e = _e;
    setState(() => e.situacao = e.situacao == s ? '' : s);
    e.observacao = _obs.text.trim();
    final id = await _registro();
    await Db.i.salvarReinspItem(id, situacao: e.situacao, observacao: e.observacao);
  }

  Future<void> _ir(int novo) async {
    await Ditado.i.parar();
    _gravarAgora();
    setState(() {
      _i = novo;
      _obs.text = _e.observacao;
      _sugestao = null;
    });
  }

  Future<void> _foto(ImageSource fonte) async {
    try {
      final List<XFile> arquivos;
      if (fonte == ImageSource.camera) {
        final x = await _picker.pickImage(source: ImageSource.camera, maxWidth: 1600, maxHeight: 1600, imageQuality: 82);
        arquivos = [if (x != null) x];
      } else {
        arquivos = await _picker.pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 82);
      }
      if (arquivos.isEmpty) return;
      final e = _e;
      final id = await _registro();
      for (final x in arquivos) {
        final f = await Db.i.adicionarFotoReinsp(id, File(x.path));
        e.fotosNovas = [...e.fotosNovas, f];
      }
      if (mounted) setState(() {});
    } catch (err) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro na foto: $err')));
    }
  }

  Future<void> _verFoto(Foto f, {required bool nova}) async {
    final apagar = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => FotoTela(f, podeApagar: nova)),
    );
    if (!mounted) return;
    if (apagar == true && nova) {
      await Db.i.excluirFoto(f);
      _e.fotosNovas = _e.fotosNovas.where((x) => x.id != f.id).toList();
    }
    setState(() {});
  }

  Future<void> _ia() async {
    final e = _e;
    await Gemini.i.carregar();
    if (!mounted) return;
    if (!Gemini.i.configurado) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => const IAConfigScreen()));
      if (!Gemini.i.configurado) return;
    }
    setState(() {
      _ocupadoIA = true;
      _sugestao = null;
    });
    try {
      final s = await compararReinspecao(e);
      if (mounted && identical(e, _e)) setState(() => _sugestao = s);
    } catch (err) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$err')));
    } finally {
      if (mounted) setState(() => _ocupadoIA = false);
    }
  }

  Future<void> _usarSugestao() async {
    final s = _sugestao;
    if (s == null) return;
    if (s.justificativa.isNotEmpty) {
      final atual = _obs.text.trim();
      _obs.text = atual.isEmpty ? s.justificativa : '$atual ${s.justificativa}';
    }
    setState(() => _sugestao = null);
    _e.situacao = '';
    await _situacao(s.situacao);
  }

  @override
  Widget build(BuildContext context) {
    final e = _e;
    final it = e.item;
    final n = widget.entradas.length;
    final cs = Theme.of(context).colorScheme;

    Widget secao(IconData icone, String titulo, List<Widget> filhos, {Color? cor}) => Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                CaixaIcone(icone, cor ?? cs.primary, tamanho: 34),
                const SizedBox(width: 10),
                Expanded(child: Text(titulo, style: Theme.of(context).textTheme.titleMedium)),
              ]),
              const SizedBox(height: 12),
              ...filhos,
            ]),
          ),
        );

    Widget info(String rotulo, String valor) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(rotulo.toUpperCase(),
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: cs.onSurfaceVariant)),
            const SizedBox(height: 2),
            Text(valor.isEmpty ? '-' : valor),
          ]),
        );

    final originais = secao(Icons.history_rounded, 'Vistoria original', [
      if (it.fotos.isNotEmpty)
        SizedBox(
          height: 120,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final f in it.fotos)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: MiniaturaFoto(f,
                    tamanho: 120,
                    rotulo: 'Nº ${f.numero} · ${dataCurta(f.criadoEm)}',
                    onTap: () => _verFoto(f, nova: false)),
              ),
          ]),
        ),
      const SizedBox(height: 12),
      info('Descrição', it.descricao),
      info('Recomendação', it.recomendacao),
      Wrap(spacing: 6, runSpacing: 6, children: [
        if (it.criticidade.isNotEmpty) Etiqueta.criticidade(it.criticidade),
        if (it.prazo.isNotEmpty) Etiqueta('Prazo: ${it.prazo}', Cores.marinhoClaro, icone: Icons.schedule),
        if (it.dataProgramada != null)
          Etiqueta('Programada: ${dataNumerica(it.dataProgramada!)}', Cores.marinhoClaro, icone: Icons.event),
        if (it.responsavel.isNotEmpty) Etiqueta(it.responsavel, Cores.marinhoClaro, icone: Icons.person_outline),
      ]),
    ]);

    final novas = secao(Icons.fact_check_outlined, 'Reinspeção', [
      SizedBox(
        height: 120,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Material(
              color: Cores.marinho,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _foto(_semCamera ? ImageSource.gallery : ImageSource.camera),
                onLongPress: () => _foto(ImageSource.gallery),
                child: SizedBox(
                  width: 110,
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(_semCamera ? Icons.add_photo_alternate_rounded : Icons.photo_camera_rounded,
                        color: Cores.ambar, size: 34),
                    const SizedBox(height: 6),
                    Text(_semCamera ? 'Adicionar foto' : 'Foto nova',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                    if (!_semCamera)
                      const Text('segure: galeria', style: TextStyle(color: Colors.white60, fontSize: 11)),
                  ]),
                ),
              ),
            ),
          ),
          for (final f in e.fotosNovas)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: MiniaturaFoto(f,
                  tamanho: 120,
                  rotulo: '${f.rotulo} · ${dataCurta(f.criadoEm)}',
                  onTap: () => _verFoto(f, nova: true)),
            ),
        ]),
      ),
      const SizedBox(height: 14),
      Text('SITUAÇÃO', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: cs.onSurfaceVariant)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final s in situacoesReinsp)
          ChoiceChip(
            avatar: Icon(iconeSituacao(s), size: 18, color: e.situacao == s ? Colors.white : corSituacao(s)),
            label: Text(s),
            selected: e.situacao == s,
            showCheckmark: false,
            selectedColor: corSituacao(s),
            labelStyle: TextStyle(color: e.situacao == s ? Colors.white : null, fontWeight: FontWeight.w700),
            onSelected: (_) => _situacao(s),
          ),
      ]),
      const SizedBox(height: 14),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: TextField(
            controller: _obs,
            onChanged: (_) => _obsMudou(),
            minLines: 2,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Observação da reinspeção', hintText: 'O que foi visto no local'),
          ),
        ),
        if (Ditado.disponivel) ...[
          const SizedBox(width: 8),
          BotaoDitado(controller: _obs, onChanged: _obsMudou),
        ],
      ]),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(foregroundColor: Cores.roxo, side: const BorderSide(color: Cores.roxo)),
        onPressed: _ocupadoIA || e.fotosNovas.isEmpty || it.fotos.isEmpty ? null : _ia,
        icon: _ocupadoIA
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.auto_awesome_rounded),
        label: Text(e.fotosNovas.isEmpty ? 'Comparar com IA (tire a foto nova antes)' : 'Comparar antes e depois com IA'),
      ),
      if (_sugestao != null) ...[
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Cores.roxo.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Cores.roxo.withValues(alpha: 0.4)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.auto_awesome_rounded, color: Cores.roxo, size: 18),
              const SizedBox(width: 6),
              const Text('A IA sugere: ', style: TextStyle(fontWeight: FontWeight.w700)),
              Etiqueta(_sugestao!.situacao, corSituacao(_sugestao!.situacao), icone: iconeSituacao(_sugestao!.situacao)),
            ]),
            if (_sugestao!.justificativa.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(_sugestao!.justificativa),
            ],
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton(onPressed: () => setState(() => _sugestao = null), child: const Text('Descartar')),
              const SizedBox(width: 6),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Cores.roxo),
                onPressed: _usarSugestao,
                child: const Text('Usar'),
              ),
            ]),
          ]),
        ),
      ],
    ]);

    final largo = MediaQuery.sizeOf(context).width >= 900;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) Ditado.i.parar();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${e.area} › ${e.ambiente}', style: const TextStyle(fontSize: 16), overflow: TextOverflow.ellipsis),
            Text('Patologia ${_i + 1} de $n', style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
          ]),
        ),
        body: ListView(
          key: ValueKey(_i),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
          children: largo
              ? [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: originais),
                    const SizedBox(width: 12),
                    Expanded(child: novas),
                  ]),
                ]
              : [originais, const SizedBox(height: 12), novas],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(children: [
              IconButton.outlined(
                tooltip: 'Anterior',
                style: IconButton.styleFrom(minimumSize: const Size(54, 54)),
                onPressed: _i > 0 ? () => _ir(_i - 1) : null,
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54), backgroundColor: Cores.marinho),
                  onPressed: _i < n - 1 ? () => _ir(_i + 1) : () => Navigator.maybePop(context),
                  icon: Icon(_i < n - 1 ? Icons.chevron_right_rounded : Icons.check_rounded),
                  label: Text(_i < n - 1 ? 'Próxima · ${_i + 1} de $n' : 'Concluir', style: const TextStyle(fontSize: 16)),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
