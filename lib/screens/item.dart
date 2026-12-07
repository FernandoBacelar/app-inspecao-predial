import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../db.dart';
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
  final _desc = TextEditingController();
  final _rec = TextEditingController();
  Timer? _timer;
  bool _excluido = false;
  final _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final it = await Db.i.item(widget.itemId);
    final amb = await Db.i.ambiente(it.ambienteId);
    _desc.text = it.descricao;
    _rec.text = it.recomendacao;
    if (!mounted) return;
    setState(() {
      _it = it;
      _amb = amb;
    });
    if (widget.novo && it.fotos.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _foto(ImageSource.camera));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _desc.dispose();
    _rec.dispose();
    super.dispose();
  }

  void _mudou() {
    final it = _it;
    if (it == null) return;
    it.descricao = _desc.text;
    it.recomendacao = _rec.text;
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
    if (it.vazio) {
      await Db.i.excluirItem(it.id); // nada foi preenchido: não deixa item fantasma
    } else {
      await Db.i.salvarItem(it);
    }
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
    await Db.i.excluirItem(widget.itemId);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _prazoOutro() async {
    final v = await pedirNome(context, titulo: 'Prazo', inicial: _it!.prazo,
        sugestoes: const ['15 dias', '2 meses', '18 meses', '24 meses']);
    if (v != null) _set(() => _it!.prazo = v);
  }

  // ------------------------------------------------------------------ UI

  Widget _fotos() {
    final it = _it!;
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: 132,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final f in it.fotos)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: GestureDetector(
                onTap: () => _verFoto(f),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Stack(children: [
                    Image.file(File(f.caminho), width: 132, height: 132, fit: BoxFit.cover, cacheWidth: 400),
                    Positioned(
                      left: 0,
                      bottom: 0,
                      child: Container(
                        color: Colors.black54,
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: Text('Nº ${f.numero}', style: const TextStyle(color: Colors.white, fontSize: 12)),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          // Botão grande de câmera; toque longo abre a galeria
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => _foto(ImageSource.camera),
            onLongPress: () => _foto(ImageSource.gallery),
            child: Container(
              width: 132,
              decoration: BoxDecoration(
                color: cs.primaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.add_a_photo, size: 40, color: cs.onPrimaryContainer),
                const SizedBox(height: 6),
                Text(it.fotos.isEmpty ? 'Tirar foto' : 'Outra foto',
                    style: TextStyle(color: cs.onPrimaryContainer)),
                Text('(segure: galeria)', style: TextStyle(color: cs.onPrimaryContainer, fontSize: 10)),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _rotulo(String t) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(t, style: Theme.of(context).textTheme.titleSmall),
      );

  List<Widget> _camposPrincipais() {
    final it = _it!;
    return [
      TextField(
        controller: _desc,
        onChanged: (_) => _mudou(),
        minLines: 3,
        maxLines: 8,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Descrição da patologia',
          border: OutlineInputBorder(),
          alignLabelWithHint: true,
        ),
      ),
      const SizedBox(height: 8),
      BotaoDitado(controller: _desc, onChanged: _mudou, grande: true),
      _rotulo('Local'),
      Row(children: [
        for (final (nome, valor, set) in [
          ('Piso', it.piso, (bool v) => it.piso = v),
          ('Parede', it.parede, (bool v) => it.parede = v),
          ('Teto', it.teto, (bool v) => it.teto = v),
        ])
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: FilterChip(
                label: SizedBox(width: double.infinity, child: Text(nome, textAlign: TextAlign.center)),
                padding: const EdgeInsets.symmetric(vertical: 10),
                selected: valor,
                onSelected: (v) => _set(() => set(v)),
              ),
            ),
          ),
      ]),
    ];
  }

  List<Widget> _camposOpcionais() {
    final it = _it!;
    final prazoCustom = it.prazo.isNotEmpty && !prazosSugeridos.contains(it.prazo);
    return [
      _rotulo('Recomendação técnica'),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: TextField(
            controller: _rec,
            onChanged: (_) => _mudou(),
            minLines: 2,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'Recomenda-se…'),
          ),
        ),
        const SizedBox(width: 8),
        BotaoDitado(controller: _rec, onChanged: _mudou),
      ]),
      _rotulo('Criticidade'),
      SegmentedButton<String>(
        segments: [for (final c in criticidades) ButtonSegment(value: c, label: Text(c))],
        selected: {if (it.criticidade.isNotEmpty) it.criticidade},
        emptySelectionAllowed: true,
        showSelectedIcon: false,
        onSelectionChanged: (s) => _set(() => it.criticidade = s.isEmpty ? '' : s.first),
      ),
      _rotulo('Prazo'),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final p in prazosSugeridos)
          ChoiceChip(
            label: Text(p),
            selected: it.prazo == p,
            onSelected: (v) => _set(() => it.prazo = v ? p : ''),
          ),
        ChoiceChip(
          label: Text(prazoCustom ? it.prazo : 'Outro…'),
          selected: prazoCustom,
          onSelected: (_) => _prazoOutro(),
        ),
      ]),
      if (it.incompleto)
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Row(children: [
            const Icon(Icons.warning_amber_rounded, color: Colors.orange),
            const SizedBox(width: 6),
            Expanded(
              child: Text('Pode preencher depois. Falta: ${it.faltando.join(', ')}.',
                  style: const TextStyle(color: Colors.orange)),
            ),
          ]),
        ),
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
          title: Text(_amb?.nome ?? ''),
          actions: [
            IconButton(tooltip: 'Excluir', icon: const Icon(Icons.delete_outline), onPressed: _excluir),
            IconButton(
              tooltip: 'Concluir',
              icon: const Icon(Icons.check),
              onPressed: () => Navigator.maybePop(context),
            ),
          ],
        ),
        body: it == null
            ? const Center(child: CircularProgressIndicator())
            : LayoutBuilder(builder: (context, c) {
                if (c.maxWidth >= 700) {
                  // Fold aberto: duas colunas
                  return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: ListView(padding: const EdgeInsets.all(16), children: [
                        _fotos(),
                        const SizedBox(height: 16),
                        ..._camposPrincipais(),
                      ]),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: ListView(padding: const EdgeInsets.all(16), children: _camposOpcionais()),
                    ),
                  ]);
                }
                // Fold fechado: uma coluna, captura rápida no topo
                return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 32), children: [
                  _fotos(),
                  const SizedBox(height: 16),
                  ..._camposPrincipais(),
                  const Divider(height: 32),
                  ..._camposOpcionais(),
                ]);
              }),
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
              icon: const Icon(Icons.delete),
              onPressed: () async {
                if (await confirmar(context, 'Apagar foto nº ${f.numero}?', 'A foto será apagada do celular.')) {
                  if (context.mounted) Navigator.pop(context, true);
                }
              },
            ),
          ],
        ),
        body: InteractiveViewer(child: Center(child: Image.file(File(f.caminho)))),
      );
}
