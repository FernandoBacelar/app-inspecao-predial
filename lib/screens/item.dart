import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../db.dart';
import '../tema.dart';
import '../widgets/comum.dart';
import '../widgets/ditado.dart';

/// Captura e edição de uma patologia: fotos, ditado, Piso/Parede/Teto,
/// recomendação, criticidade e prazo. Salva sozinho a cada alteração.
class ItemScreen extends StatefulWidget {
  final int itemId;
  final bool novo;
  const ItemScreen({super.key, required this.itemId, this.novo = false});

  @override
  State<ItemScreen> createState() => _ItemScreenState();
}

class _ItemScreenState extends State<ItemScreen> {
  Item? _it;
  Ambiente? _amb;
  /// Patologia mostrada agora (Anterior/Próxima troca sem sair da tela).
  late int _itemId = widget.itemId;
  late bool _novo = widget.novo;
  /// Patologias do ambiente, na ordem da lista.
  List<int> _ids = const [];
  bool _trocando = false;
  final _desc = TextEditingController();
  final _rec = TextEditingController();
  final _obs = TextEditingController();
  final _resp = TextEditingController();
  final _respFoco = FocusNode();
  List<String> _responsaveis = const [];
  Timer? _timer;
  bool _excluido = false;
  final _picker = ImagePicker();

  /// No notebook (Windows) não há câmera: as fotos vêm de arquivos.
  static final _semCamera = Platform.isWindows;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final it = await Db.i.item(_itemId);
    final amb = await Db.i.ambiente(it.ambienteId);
    final ids = await Db.i.idsItens(it.ambienteId);
    _desc.text = it.descricao;
    _rec.text = it.recomendacao;
    _obs.text = it.observacao;
    _resp.text = it.responsavel;
    final resps = await Db.i.responsaveisUsados();
    if (!mounted) return;
    setState(() {
      _it = it;
      _amb = amb;
      _ids = ids;
      _responsaveis = resps;
    });
    if (_novo && it.fotos.isEmpty && !_semCamera) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _foto(ImageSource.camera));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _desc.dispose();
    _rec.dispose();
    _obs.dispose();
    _resp.dispose();
    _respFoco.dispose();
    super.dispose();
  }

  void _mudou() {
    final it = _it;
    if (it == null) return;
    it.descricao = _desc.text;
    it.recomendacao = _rec.text;
    it.observacao = _obs.text;
    it.responsavel = _resp.text;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 500), () => Db.i.salvarItem(it));
  }

  void _set(VoidCallback f) {
    setState(f);
    _mudou();
  }

  Future<void> _finalizar() async {
    _timer?.cancel();
    final it = _it;
    if (it == null || _excluido) return;
    await Ditado.i.parar();
    it.descricao = _desc.text.trim();
    it.recomendacao = _rec.text.trim();
    it.observacao = _obs.text.trim();
    it.responsavel = _resp.text.trim();
    if (it.vazio) {
      await Db.i.excluirItem(it.id); // nada foi preenchido: não deixa item fantasma
    } else {
      await Db.i.salvarItem(it);
    }
  }

  /// Salva a patologia atual e mostra outra do mesmo ambiente.
  Future<void> _irPara(int? id, {bool nova = false}) async {
    final it = _it;
    if (it == null || _trocando) return;
    _trocando = true;
    try {
      await _finalizar();
      final destino = nova ? await Db.i.criarItem(it.ambienteId) : id;
      if (destino == null || !mounted) return;
      setState(() {
        _itemId = destino;
        _novo = nova;
        _it = null;
        _excluido = false;
        _trocar();
      });
      await _carregar();
    } finally {
      _trocando = false;
    }
  }

  /// Hook para zerar estados extras ao trocar de patologia.
  void _trocar() {}

  Widget _barraNavegacao() {
    final i = _ids.indexOf(_itemId);
    final anterior = i > 0 ? _ids[i - 1] : null;
    final proxima = i >= 0 && i < _ids.length - 1 ? _ids[i + 1] : null;
    final largo = MediaQuery.sizeOf(context).width >= 600;
    Widget lado(IconData icone, String texto, VoidCallback? acao, {bool direita = false}) => largo
        ? (direita
            ? OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 54)),
                onPressed: acao,
                icon: Icon(icone),
                label: Text(texto),
                iconAlignment: IconAlignment.end,
              )
            : OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 54)),
                onPressed: acao,
                icon: Icon(icone),
                label: Text(texto),
              ))
        : IconButton.outlined(
            tooltip: texto,
            style: IconButton.styleFrom(minimumSize: const Size(54, 54)),
            onPressed: acao,
            icon: Icon(icone),
          );
    return Row(children: [
      lado(Icons.chevron_left_rounded, 'Anterior', anterior == null ? null : () => _irPara(anterior)),
      const SizedBox(width: 8),
      Expanded(
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(54),
            backgroundColor: Cores.marinho,
          ),
          onPressed: () => Navigator.maybePop(context),
          icon: const Icon(Icons.check_rounded),
          label: Text(i < 0 ? 'Concluir' : 'Concluir · ${i + 1} de ${_ids.length}',
              style: const TextStyle(fontSize: 16)),
        ),
      ),
      const SizedBox(width: 8),
      proxima != null
          ? lado(Icons.chevron_right_rounded, 'Próxima', () => _irPara(proxima), direita: true)
          : lado(Icons.add_rounded, 'Nova patologia', () => _irPara(null, nova: true), direita: true),
    ]);
  }

  Future<void> _foto(ImageSource fonte) async {
    final it = _it;
    if (it == null) return;
    try {
      final List<XFile> arquivos;
      if (fonte == ImageSource.camera) {
        final x = await _picker.pickImage(
            source: ImageSource.camera, maxWidth: 1600, maxHeight: 1600, imageQuality: 82);
        arquivos = [if (x != null) x];
      } else {
        arquivos = await _picker.pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 82);
      }
      for (final x in arquivos) {
        final f = await Db.i.adicionarFoto(it.id, File(x.path));
        it.fotos = [...it.fotos, f];
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro na foto: $e')));
      }
    }
  }

  Future<void> _verFoto(Foto f) async {
    final apagar = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => _FotoTela(f)),
    );
    if (apagar == true) {
      await Db.i.excluirFoto(f);
      setState(() => _it!.fotos = _it!.fotos.where((x) => x.id != f.id).toList());
    }
  }

  Future<void> _excluir() async {
    if (!await confirmar(context, 'Excluir esta patologia?', 'As fotos dela também serão apagadas.')) return;
    _excluido = true;
    _timer?.cancel();
    await Db.i.excluirItem(_itemId);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _escolherData() async {
    final it = _it!;
    final hoje = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: it.dataProgramada ?? hoje,
      firstDate: DateTime(hoje.year - 2),
      lastDate: DateTime(hoje.year + 10),
      helpText: 'Data programada de execução',
    );
    if (d != null) _set(() => it.dataProgramada = d);
  }

  Future<void> _prazoOutro() async {
    final v = await pedirNome(context, titulo: 'Prazo', inicial: _it!.prazo,
        sugestoes: const ['15 dias', '2 meses', '18 meses', '24 meses']);
    if (v != null) _set(() => _it!.prazo = v);
  }

  // ------------------------------------------------------------------ UI

  Widget _fotos() {
    final it = _it!;
    return SizedBox(
      height: 150,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          // Botão grande de câmera; toque longo abre a galeria
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Material(
              color: Cores.marinho,
              borderRadius: BorderRadius.circular(22),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _foto(_semCamera ? ImageSource.gallery : ImageSource.camera),
                onLongPress: () => _foto(ImageSource.gallery),
                child: SizedBox(
                  width: 130,
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: const BoxDecoration(color: Cores.ambar, shape: BoxShape.circle),
                      child: Icon(_semCamera ? Icons.add_photo_alternate_rounded : Icons.photo_camera_rounded,
                          size: 30, color: const Color(0xFF2B1A00)),
                    ),
                    const SizedBox(height: 10),
                    Text(_semCamera ? 'Adicionar foto' : (it.fotos.isEmpty ? 'Tirar foto' : 'Outra foto'),
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                    Text(_semCamera ? 'de um arquivo' : 'segure: galeria',
                        style: const TextStyle(color: Colors.white60, fontSize: 11)),
                  ]),
                ),
              ),
            ),
          ),
          for (final f in it.fotos)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: GestureDetector(
                onTap: () => _verFoto(f),
                child: Hero(
                  tag: 'foto_${f.id}',
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: Stack(children: [
                      Image.file(File(f.caminho), width: 150, height: 150, fit: BoxFit.cover, cacheWidth: 450),
                      Positioned(
                        left: 8,
                        bottom: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
                          child: Text('Nº ${f.numero}',
                              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Cartão de seção com ícone e título.
  Widget _secao(IconData icone, String titulo, List<Widget> filhos, {Widget? extra}) => Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              CaixaIcone(icone, Theme.of(context).colorScheme.primary, tamanho: 34),
              const SizedBox(width: 10),
              Expanded(child: Text(titulo, style: Theme.of(context).textTheme.titleMedium)),
              if (extra != null) extra,
            ]),
            const SizedBox(height: 14),
            ...filhos,
          ]),
        ),
      );

  Widget _opcional() => Text('opcional', style: TextStyle(color: Theme.of(context).colorScheme.outline, fontSize: 12));

  List<Widget> _camposPrincipais() {
    final it = _it!;
    return [
      _secao(Icons.photo_library_outlined, 'Fotos', [_fotos()],
          extra: Text('${it.fotos.length}', style: Theme.of(context).textTheme.titleMedium)),
      const SizedBox(height: 12),
      _secao(Icons.record_voice_over_outlined, 'Descrição da patologia', [
        TextField(
          controller: _desc,
          onChanged: (_) => _mudou(),
          minLines: 3,
          maxLines: 8,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Dite ou digite o que foi encontrado…'),
        ),
        if (Ditado.disponivel) ...[
          const SizedBox(height: 10),
          BotaoDitado(controller: _desc, onChanged: _mudou, grande: true),
        ],
      ]),
      const SizedBox(height: 12),
      _secao(Icons.view_in_ar_outlined, 'Onde', [
        Row(children: [
          for (final (nome, icone, valor, set) in [
            ('Piso', Icons.grid_on_rounded, it.piso, (bool v) => it.piso = v),
            ('Parede', Icons.border_left_rounded, it.parede, (bool v) => it.parede = v),
            ('Teto', Icons.border_top_rounded, it.teto, (bool v) => it.teto = v),
          ])
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: _Alternador(
                  rotulo: nome,
                  icone: icone,
                  marcado: valor,
                  cor: Cores.marinhoClaro,
                  onTap: () => _set(() => set(!valor)),
                ),
              ),
            ),
        ]),
      ]),
    ];
  }

  List<Widget> _camposOpcionais() {
    final it = _it!;
    final prazoCustom = it.prazo.isNotEmpty && !prazosSugeridos.contains(it.prazo);
    return [
      if (it.incompleto)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Cores.ambar.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Cores.ambar.withValues(alpha: 0.4)),
            ),
            child: Row(children: [
              const Icon(Icons.edit_note_rounded, color: Cores.ambar),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Pode completar depois. Falta: ${it.faltando.join(', ')}.',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
            ]),
          ),
        ),
      _secao(Icons.engineering_outlined, 'Recomendação técnica', [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: TextField(
              controller: _rec,
              onChanged: (_) => _mudou(),
              minLines: 2,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(hintText: 'Recomenda-se…'),
            ),
          ),
          if (Ditado.disponivel) ...[
            const SizedBox(width: 8),
            BotaoDitado(controller: _rec, onChanged: _mudou),
          ],
        ]),
      ], extra: _opcional()),
      const SizedBox(height: 12),
      _secao(Icons.speed_rounded, 'Criticidade', [
        Row(children: [
          for (final c in criticidades)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: _Alternador(
                  rotulo: c,
                  icone: switch (c) {
                    'Mínima' => Icons.signal_cellular_alt_1_bar_rounded,
                    'Média' => Icons.signal_cellular_alt_2_bar_rounded,
                    _ => Icons.signal_cellular_alt_rounded,
                  },
                  marcado: it.criticidade == c,
                  cor: Cores.criticidade(c),
                  onTap: () => _set(() => it.criticidade = it.criticidade == c ? '' : c),
                ),
              ),
            ),
        ]),
      ], extra: _opcional()),
      const SizedBox(height: 12),
      _secao(Icons.event_available_outlined, 'Prazo', [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final p in prazosSugeridos)
            ChoiceChip(
              label: Text(p),
              selected: it.prazo == p,
              onSelected: (v) => _set(() => it.prazo = v ? p : ''),
            ),
          ChoiceChip(
            avatar: prazoCustom ? null : const Icon(Icons.add, size: 18),
            label: Text(prazoCustom ? it.prazo : 'Outro'),
            selected: prazoCustom,
            onSelected: (_) => _prazoOutro(),
          ),
        ]),
      ], extra: _opcional()),
      const SizedBox(height: 12),
      _secao(Icons.sticky_note_2_outlined, 'Observações', [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: TextField(
              controller: _obs,
              onChanged: (_) => _mudou(),
              minLines: 2,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(hintText: 'Sai no relatório, abaixo da recomendação'),
            ),
          ),
          if (Ditado.disponivel) ...[
            const SizedBox(width: 8),
            BotaoDitado(controller: _obs, onChanged: _mudou),
          ],
        ]),
      ], extra: _opcional()),
      const SizedBox(height: 12),
      _secao(Icons.event_note_outlined, 'Execução', [
        Text('Sai na lista do relatório e no Excel (não nas fichas de fotos). Em branco, o cliente preenche.',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12.5)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          OutlinedButton.icon(
            onPressed: _escolherData,
            icon: const Icon(Icons.calendar_month_outlined),
            label: Text(it.dataProgramada == null
                ? 'Data programada'
                : 'Programada: ${dataNumerica(it.dataProgramada!)}'),
          ),
          if (it.dataProgramada != null)
            IconButton(
              tooltip: 'Limpar data',
              onPressed: () => _set(() => it.dataProgramada = null),
              icon: const Icon(Icons.close_rounded),
            ),
        ]),
        const SizedBox(height: 10),
        RawAutocomplete<String>(
          textEditingController: _resp,
          focusNode: _respFoco,
          optionsBuilder: (v) {
            final t = v.text.trim().toLowerCase();
            return _responsaveis.where((r) => r.toLowerCase().contains(t) && r.toLowerCase() != t);
          },
          onSelected: (_) => _mudou(),
          fieldViewBuilder: (context, controller, foco, enviar) => TextField(
            controller: controller,
            focusNode: foco,
            onChanged: (_) => _mudou(),
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Responsável',
              hintText: 'Ex.: Síndico, Construtora, Zeladoria',
              prefixIcon: Icon(Icons.person_outline),
            ),
          ),
          optionsViewBuilder: (context, escolher, opcoes) => Align(
            alignment: Alignment.topLeft,
            child: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220, maxWidth: 420),
                child: ListView(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  children: [
                    for (final o in opcoes)
                      ListTile(dense: true, leading: const Icon(Icons.history, size: 18), title: Text(o), onTap: () => escolher(o)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ], extra: _opcional()),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final it = _it;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _finalizar();
        if (mounted) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Patologia', style: TextStyle(fontSize: 12, color: Cores.ambar, fontWeight: FontWeight.w800)),
            Text(_amb?.nome ?? '', overflow: TextOverflow.ellipsis),
          ]),
          actions: [
            IconButton(tooltip: 'Excluir', icon: const Icon(Icons.delete_outline), onPressed: _excluir),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: _barraNavegacao(),
          ),
        ),
        body: it == null
            ? const Center(child: CircularProgressIndicator())
            : LayoutBuilder(key: ValueKey(_itemId), builder: (context, c) {
                if (c.maxWidth >= 700) {
                  // Fold aberto: duas colunas
                  return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: ListView(padding: const EdgeInsets.all(16), children: _camposPrincipais()),
                    ),
                    Expanded(
                      child: ListView(
                          padding: const EdgeInsets.fromLTRB(0, 16, 16, 16), children: _camposOpcionais()),
                    ),
                  ]);
                }
                // Fold fechado: uma coluna, captura rápida no topo
                return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 24), children: [
                  ..._camposPrincipais(),
                  const SizedBox(height: 12),
                  ..._camposOpcionais(),
                ]);
              }),
      ),
    );
  }
}

/// Botão quadrado que liga/desliga (Piso/Parede/Teto, criticidade).
class _Alternador extends StatelessWidget {
  final String rotulo;
  final IconData icone;
  final bool marcado;
  final Color cor;
  final VoidCallback onTap;
  const _Alternador({required this.rotulo, required this.icone, required this.marcado, required this.cor, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        color: marcado ? cor : cs.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: marcado ? cor : cs.outlineVariant),
        boxShadow: marcado ? [BoxShadow(color: cor.withValues(alpha: 0.35), blurRadius: 10, offset: const Offset(0, 4))] : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Column(children: [
              Icon(marcado ? Icons.check_circle_rounded : icone, color: marcado ? Colors.white : cor),
              const SizedBox(height: 6),
              Text(rotulo,
                  style: TextStyle(
                      fontWeight: FontWeight.w800, color: marcado ? Colors.white : cs.onSurface)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _FotoTela extends StatelessWidget {
  final Foto f;
  const _FotoTela(this.f);

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text('Foto nº ${f.numero}'),
          actions: [
            IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (await confirmar(context, 'Apagar foto nº ${f.numero}?', 'A foto será apagada do celular.')) {
                  if (context.mounted) Navigator.pop(context, true);
                }
              },
            ),
          ],
        ),
        body: InteractiveViewer(
          child: Center(child: Hero(tag: 'foto_${f.id}', child: Image.file(File(f.caminho)))),
        ),
      );
}
