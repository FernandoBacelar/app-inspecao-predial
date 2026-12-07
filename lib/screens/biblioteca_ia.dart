import 'package:flutter/material.dart';

import '../ia/biblioteca.dart';
import '../tema.dart';
import '../widgets/comum.dart';

/// Etapa 6: ver e apagar o que a IA aprendeu (exemplos usados nas sugestões).
class BibliotecaIAScreen extends StatefulWidget {
  const BibliotecaIAScreen({super.key});

  @override
  State<BibliotecaIAScreen> createState() => _BibliotecaIAScreenState();
}

class _BibliotecaIAScreenState extends State<BibliotecaIAScreen> {
  bool _pronta = false;

  @override
  void initState() {
    super.initState();
    BibliotecaIA.i.carregar().then((_) {
      if (mounted) setState(() => _pronta = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final b = BibliotecaIA.i;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Biblioteca da IA'),
        actions: [
          if (b.itens.isNotEmpty)
            IconButton(
              tooltip: 'Apagar tudo',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: () async {
                if (await confirmar(context, 'Apagar toda a biblioteca?',
                    'A IA deixa de usar estes exemplos. As patologias das obras não são apagadas.',
                    ok: 'Apagar')) {
                  await b.limpar();
                  setState(() {});
                }
              },
            ),
        ],
      ),
      body: !_pronta
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              Text(
                'Quando a IA ajuda numa patologia, a versão final que você aprovou (com as suas correções) '
                'fica guardada aqui. Nas próximas sugestões a IA usa os exemplos mais parecidos para escrever '
                'do seu jeito. Fica só neste aparelho.',
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              if (b.itens.isEmpty)
                const Vazio(Icons.auto_stories_rounded, 'Biblioteca vazia',
                    'Use "Sugerir com IA" ou "Passar a limpo" numa patologia e conclua o item.'),
              for (final e in [...b.itens])
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(e.descricao, style: const TextStyle(fontWeight: FontWeight.w600)),
                          const SizedBox(height: 4),
                          Text(e.recomendacao, style: TextStyle(color: cs.onSurfaceVariant)),
                          const SizedBox(height: 6),
                          Wrap(spacing: 6, children: [
                            if (e.criticidade.isNotEmpty) Etiqueta.criticidade(e.criticidade),
                            if (e.prazo.isNotEmpty) Etiqueta(e.prazo, cs.onSurfaceVariant, icone: Icons.schedule_rounded),
                          ]),
                        ]),
                      ),
                      IconButton(
                        tooltip: 'Apagar',
                        icon: const Icon(Icons.close_rounded, color: Cores.cinza),
                        onPressed: () async {
                          await b.remover(e);
                          setState(() {});
                        },
                      ),
                    ]),
                  ),
                ),
            ]),
    );
  }
}
