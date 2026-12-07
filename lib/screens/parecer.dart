import 'package:flutter/material.dart';

import '../db.dart';
import '../ia/gemini.dart';
import '../ia/textos.dart';
import '../tema.dart';
import '../widgets/comum.dart';
import 'ia_config.dart';

/// Etapa 6: parecer (conclusão) da área, que vai para o relatório abaixo do
/// quadro resumo. Pode ser escrito à mão ou pela IA, e sempre é editável.
class ParecerScreen extends StatefulWidget {
  final int areaId;
  const ParecerScreen({super.key, required this.areaId});

  @override
  State<ParecerScreen> createState() => _ParecerScreenState();
}

class _ParecerScreenState extends State<ParecerScreen> {
  final _texto = TextEditingController();
  Area? _area;
  bool _ocupado = false;
  String _salvo = '';

  @override
  void initState() {
    super.initState();
    Db.i.area(widget.areaId).then((a) {
      if (!mounted) return;
      setState(() {
        _area = a;
        _salvo = a.parecer;
        _texto.text = a.parecer;
      });
    });
  }

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  Future<void> _escrever() async {
    await Gemini.i.carregar();
    if (!mounted) return;
    if (!Gemini.i.configurado) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => const IAConfigScreen()));
      if (!Gemini.i.configurado || !mounted) return;
    }
    if (_texto.text.trim().isNotEmpty &&
        !await confirmar(context, 'Substituir o texto?', 'O parecer atual será trocado pelo texto da IA.',
            ok: 'Substituir')) {
      return;
    }
    setState(() => _ocupado = true);
    try {
      final t = await escreverParecer(widget.areaId);
      if (mounted) setState(() => _texto.text = t);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _salvar() async {
    final t = _texto.text.trim();
    await Db.i.atualizarArea(widget.areaId, parecer: t);
    _salvo = t;
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (_texto.text.trim() != _salvo &&
            !await confirmar(context, 'Sair sem salvar?', 'As alterações no parecer serão perdidas.', ok: 'Sair')) {
          return;
        }
        if (context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Parecer da área', style: TextStyle(fontSize: 12, color: Cores.ambar, fontWeight: FontWeight.w800)),
            Text(_area?.nome ?? '', overflow: TextOverflow.ellipsis),
          ]),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54), backgroundColor: Cores.marinho),
              onPressed: _area == null || _ocupado ? null : _salvar,
              icon: const Icon(Icons.check_rounded),
              label: const Text('Salvar', style: TextStyle(fontSize: 16)),
            ),
          ),
        ),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Text(
            'Aparece no relatório desta área, abaixo do quadro resumo, com o título CONCLUSÃO. '
            'Deixe em branco para não aparecer.',
            style: TextStyle(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Cores.roxo, minimumSize: const Size.fromHeight(50)),
            onPressed: _ocupado || _area == null ? null : _escrever,
            icon: const Icon(Icons.auto_awesome_rounded),
            label: const Text('Escrever com IA'),
          ),
          if (_ocupado) ...[
            const SizedBox(height: 10),
            const LinearProgressIndicator(color: Cores.roxo),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _texto,
            minLines: 8,
            maxLines: 20,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              hintText: 'Conclusão técnica da vistoria desta área…',
              border: OutlineInputBorder(),
            ),
          ),
        ]),
      ),
    );
  }
}
