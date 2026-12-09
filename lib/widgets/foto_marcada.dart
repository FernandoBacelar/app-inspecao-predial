import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../db.dart';
import '../marcacao.dart';
import '../tema.dart';
import 'comum.dart';

// ---------------------------------------------------------------- tamanho da foto

final _tamanhos = <String, Size>{};

/// Tamanho da foto como o Flutter a mostra (já na orientação certa).
Future<Size> tamanhoImagem(String caminho) {
  final t = _tamanhos[caminho];
  if (t != null) return Future.value(t);
  final c = Completer<Size>();
  final stream = FileImage(File(caminho)).resolve(ImageConfiguration.empty);
  late ImageStreamListener ouvinte;
  ouvinte = ImageStreamListener((info, _) {
    final s = Size(info.image.width.toDouble(), info.image.height.toDouble());
    _tamanhos[caminho] = s;
    if (!c.isCompleted) c.complete(s);
    stream.removeListener(ouvinte);
  }, onError: (e, _) {
    if (!c.isCompleted) c.complete(const Size(4, 3));
    stream.removeListener(ouvinte);
  });
  stream.addListener(ouvinte);
  return c.future;
}

// ---------------------------------------------------------------- desenho

/// Desenha as marcações no tamanho [size] (a área exata da foto).
class MarcasPainter extends CustomPainter {
  final List<Marca> marcas;
  const MarcasPainter(this.marcas);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    for (final m in marcas) {
      final cor = Color(m.argb);
      final tinta = Paint()
        ..color = cor
        ..style = PaintingStyle.stroke
        ..strokeWidth = espessuraMarca(w, h)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final pts = [for (var i = 0; i + 1 < m.pontos.length; i += 2) Offset(m.pontos[i] * w, m.pontos[i + 1] * h)];
      if (pts.isEmpty) continue;
      switch (m.tipo) {
        case TipoMarca.seta:
          if (pts.length < 2) break;
          canvas.drawLine(pts.first, pts.last, tinta);
          for (final (a, b, c, d) in linhasPontaSeta(pts.first.dx, pts.first.dy, pts.last.dx, pts.last.dy, pontaSeta(w, h))) {
            canvas.drawLine(Offset(a, b), Offset(c, d), tinta);
          }
        case TipoMarca.retangulo:
          if (pts.length < 2) break;
          canvas.drawRect(Rect.fromPoints(pts.first, pts.last), tinta);
        case TipoMarca.circulo:
          if (pts.length < 2) break;
          canvas.drawOval(Rect.fromPoints(pts.first, pts.last), tinta);
        case TipoMarca.livre:
          final path = Path()..moveTo(pts.first.dx, pts.first.dy);
          for (final q in pts.skip(1)) {
            path.lineTo(q.dx, q.dy);
          }
          canvas.drawPath(path, tinta);
        case TipoMarca.texto:
          final texto = semAcentos(m.texto).trim().isEmpty ? '' : m.texto.trim();
          if (texto.isEmpty) break;
          final tp = TextPainter(
            text: TextSpan(
                text: texto,
                style: TextStyle(color: cor, fontSize: alturaTextoMarca(w, h) * 0.8, fontWeight: FontWeight.w600)),
            textDirection: TextDirection.ltr,
          )..layout();
          final pad = alturaTextoMarca(w, h) * 0.12;
          final r = Rect.fromLTWH(pts.first.dx, pts.first.dy - tp.height / 2 - pad, tp.width + 2 * pad, tp.height + 2 * pad);
          canvas.drawRect(r, Paint()..color = const Color(0xAA000000));
          tp.paint(canvas, Offset(r.left + pad, r.top + pad));
      }
    }
  }

  @override
  bool shouldRepaint(MarcasPainter old) => true;
}

/// Foto com as marcações por cima, ajustada como [fit] (cover nas miniaturas,
/// contain na visualização). Sem marcações é só a foto.
class FotoComMarcas extends StatelessWidget {
  final Foto foto;
  final BoxFit fit;
  final int? cacheWidth;
  const FotoComMarcas(this.foto, {super.key, this.fit = BoxFit.cover, this.cacheWidth});

  @override
  Widget build(BuildContext context) {
    final imagem = Image.file(File(foto.caminho),
        fit: BoxFit.fill, cacheWidth: cacheWidth, errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.black12));
    if (!foto.marcada) {
      return Image.file(File(foto.caminho),
          fit: fit, cacheWidth: cacheWidth, errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.black12));
    }
    final marcas = lerMarcas(foto.marcacoes);
    return FutureBuilder<Size>(
      future: tamanhoImagem(foto.caminho),
      builder: (context, snap) {
        final s = snap.data;
        if (s == null) return const ColoredBox(color: Colors.black12);
        return ClipRect(
          child: FittedBox(
            fit: fit,
            child: SizedBox(
              width: s.width,
              height: s.height,
              child: Stack(fit: StackFit.expand, children: [
                imagem,
                CustomPaint(painter: MarcasPainter(marcas)),
              ]),
            ),
          ),
        );
      },
    );
  }
}

/// Selo de "foto marcada" para as miniaturas.
class SeloMarcada extends StatelessWidget {
  const SeloMarcada({super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: const BoxDecoration(color: Color(0xFFE53935), shape: BoxShape.circle),
        child: const Icon(Icons.draw_rounded, size: 14, color: Colors.white),
      );
}

/// Miniatura quadrada de foto (com número, data e selo de marcada).
class MiniaturaFoto extends StatelessWidget {
  final Foto foto;
  final double tamanho;
  final VoidCallback? onTap;
  final String? rotulo;
  const MiniaturaFoto(this.foto, {super.key, this.tamanho = 150, this.onTap, this.rotulo});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(tamanho > 100 ? 22 : 14),
          child: SizedBox(
            width: tamanho,
            height: tamanho,
            child: Stack(fit: StackFit.expand, children: [
              FotoComMarcas(foto, cacheWidth: (tamanho * 3).round()),
              Positioned(
                left: 6,
                bottom: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
                  child: Text(rotulo ?? 'Nº ${foto.rotulo}',
                      style: TextStyle(color: Colors.white, fontSize: tamanho > 100 ? 12 : 10.5, fontWeight: FontWeight.w700)),
                ),
              ),
              if (foto.marcada) const Positioned(right: 6, top: 6, child: SeloMarcada()),
            ]),
          ),
        ),
      );
}

// ---------------------------------------------------------------- visualização

/// Foto em tela cheia, com zoom, e os botões Marcar e Apagar.
/// Devolve true se a foto deve ser apagada.
class FotoTela extends StatefulWidget {
  final Foto foto;
  final bool podeApagar;
  const FotoTela(this.foto, {super.key, this.podeApagar = true});

  @override
  State<FotoTela> createState() => _FotoTelaState();
}

class _FotoTelaState extends State<FotoTela> {
  Foto get f => widget.foto;

  Future<void> _marcar() async {
    final json = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => EditorMarcacao(f), fullscreenDialog: true),
    );
    if (json == null) return;
    await Db.i.salvarMarcacoes(f, json);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text('Foto ${f.rotulo} · ${dataNumerica(f.criadoEm)}'),
          actions: [
            TextButton.icon(
              onPressed: _marcar,
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              icon: const Icon(Icons.draw_outlined),
              label: Text(f.marcada ? 'Editar marcação' : 'Marcar'),
            ),
            if (widget.podeApagar)
              IconButton(
                tooltip: 'Apagar foto',
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  if (await confirmar(context, 'Apagar foto ${f.rotulo}?', 'A foto será apagada.')) {
                    if (context.mounted) Navigator.pop(context, true);
                  }
                },
              ),
          ],
        ),
        body: InteractiveViewer(
          maxScale: 5,
          child: SizedBox.expand(child: FotoComMarcas(f, fit: BoxFit.contain)),
        ),
      );
}

// ---------------------------------------------------------------- editor

/// Editor de marcações: devolve o JSON novo (ou null se cancelar).
class EditorMarcacao extends StatefulWidget {
  final Foto foto;
  const EditorMarcacao(this.foto, {super.key});

  @override
  State<EditorMarcacao> createState() => _EditorMarcacaoState();
}

class _EditorMarcacaoState extends State<EditorMarcacao> {
  late final List<Marca> _marcas = lerMarcas(widget.foto.marcacoes);
  TipoMarca _ferramenta = TipoMarca.seta;
  String _cor = 'vermelho';
  Marca? _atual;
  Size? _img;
  bool _mudou = false;

  @override
  void initState() {
    super.initState();
    tamanhoImagem(widget.foto.caminho).then((s) {
      if (mounted) setState(() => _img = s);
    });
  }

  Offset _norm(Offset p, Size area) =>
      Offset((p.dx / area.width).clamp(0.0, 1.0), (p.dy / area.height).clamp(0.0, 1.0));

  void _inicio(Offset p, Size area) {
    if (_ferramenta == TipoMarca.texto) return;
    final n = _norm(p, area);
    setState(() => _atual = Marca(_ferramenta, _cor, [n.dx, n.dy, n.dx, n.dy]));
  }

  void _arrasto(Offset p, Size area) {
    final a = _atual;
    if (a == null) return;
    final n = _norm(p, area);
    setState(() {
      if (a.tipo == TipoMarca.livre) {
        a.pontos.addAll([n.dx, n.dy]);
      } else {
        a.pontos[2] = n.dx;
        a.pontos[3] = n.dy;
      }
    });
  }

  void _fim() {
    final a = _atual;
    if (a == null) return;
    // traço muito pequeno (um toque sem arrastar) não vale
    final dx = (a.pontos[a.pontos.length - 2] - a.pontos[0]).abs();
    final dy = (a.pontos[a.pontos.length - 1] - a.pontos[1]).abs();
    setState(() {
      if (dx > 0.01 || dy > 0.01 || a.pontos.length > 6) {
        _marcas.add(a);
        _mudou = true;
      }
      _atual = null;
    });
  }

  Future<void> _toqueTexto(Offset p, Size area) async {
    if (_ferramenta != TipoMarca.texto) return;
    final n = _norm(p, area);
    final s = await pedirNome(context, titulo: 'Texto na foto', sugestoes: const ['Trinca', 'Infiltração', 'Fissura', 'Ver detalhe']);
    if (s == null || s.trim().isEmpty) return;
    setState(() {
      _marcas.add(Marca(TipoMarca.texto, _cor, [n.dx, n.dy], texto: s.trim()));
      _mudou = true;
    });
  }

  Future<bool> _podeSair() async {
    if (!_mudou) return true;
    return confirmar(context, 'Descartar a marcação?', 'As alterações feitas agora não serão salvas.');
  }

  @override
  Widget build(BuildContext context) {
    final s = _img;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _podeSair() && context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: const Text('Marcar foto'),
          actions: [
            IconButton(
              tooltip: 'Desfazer',
              onPressed: _marcas.isEmpty ? null : () => setState(() {
                    _marcas.removeLast();
                    _mudou = true;
                  }),
              icon: const Icon(Icons.undo_rounded),
            ),
            IconButton(
              tooltip: 'Limpar tudo',
              onPressed: _marcas.isEmpty ? null : () => setState(() {
                    _marcas.clear();
                    _mudou = true;
                  }),
              icon: const Icon(Icons.layers_clear_outlined),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Cores.ambar, foregroundColor: const Color(0xFF2B1A00)),
                onPressed: () => Navigator.pop(context, gravarMarcas(_marcas)),
                icon: const Icon(Icons.check_rounded),
                label: const Text('Salvar'),
              ),
            ),
          ],
        ),
        body: Column(children: [
          Expanded(
            child: s == null
                ? const Center(child: CircularProgressIndicator())
                : LayoutBuilder(builder: (context, c) {
                    final esc = math.min(c.maxWidth / s.width, c.maxHeight / s.height);
                    final area = Size(s.width * esc, s.height * esc);
                    return Center(
                      child: SizedBox(
                        width: area.width,
                        height: area.height,
                        child: GestureDetector(
                          onPanStart: (d) => _inicio(d.localPosition, area),
                          onPanUpdate: (d) => _arrasto(d.localPosition, area),
                          onPanEnd: (_) => _fim(),
                          onTapUp: (d) => _toqueTexto(d.localPosition, area),
                          child: Stack(fit: StackFit.expand, children: [
                            Image.file(File(widget.foto.caminho), fit: BoxFit.fill),
                            CustomPaint(painter: MarcasPainter([..._marcas, if (_atual != null) _atual!])),
                          ]),
                        ),
                      ),
                    );
                  }),
          ),
          _barra(),
        ]),
      ),
    );
  }

  Widget _barra() {
    Widget ferramenta(TipoMarca t, IconData icone, String nome) {
      final sel = _ferramenta == t;
      return Expanded(
        child: InkWell(
          onTap: () => setState(() => _ferramenta = t),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icone, color: sel ? Cores.ambar : Colors.white70),
              const SizedBox(height: 2),
              Text(nome, style: TextStyle(color: sel ? Cores.ambar : Colors.white70, fontSize: 11.5)),
            ]),
          ),
        ),
      );
    }

    Widget cor(String nome) {
      final sel = _cor == nome;
      return GestureDetector(
        onTap: () => setState(() => _cor = nome),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 8),
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: Color(coresMarca[nome]!),
            shape: BoxShape.circle,
            border: Border.all(color: sel ? Cores.ambar : Colors.white24, width: sel ? 3.5 : 1.5),
          ),
        ),
      );
    }

    return SafeArea(
      top: false,
      child: Container(
        color: const Color(0xFF111111),
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            ferramenta(TipoMarca.seta, Icons.north_east_rounded, 'Seta'),
            ferramenta(TipoMarca.circulo, Icons.circle_outlined, 'Círculo'),
            ferramenta(TipoMarca.retangulo, Icons.crop_square_rounded, 'Retângulo'),
            ferramenta(TipoMarca.livre, Icons.gesture_rounded, 'À mão livre'),
            ferramenta(TipoMarca.texto, Icons.text_fields_rounded, 'Texto'),
          ]),
          const SizedBox(height: 6),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final n in coresMarca.keys) cor(n),
          ]),
          if (_ferramenta == TipoMarca.texto)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('Toque na foto onde o texto deve ficar', style: TextStyle(color: Colors.white60, fontSize: 12)),
            ),
        ]),
      ),
    );
  }
}
