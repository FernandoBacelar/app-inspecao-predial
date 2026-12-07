import 'package:flutter/material.dart';

import '../ia/gemini.dart';
import '../tema.dart';
import '../widgets/comum.dart';
import 'biblioteca_ia.dart';

/// Botão da barra superior que abre a configuração da IA.
class BotaoIA extends StatelessWidget {
  const BotaoIA({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'Inteligência artificial',
        icon: const Icon(Icons.auto_awesome_rounded, color: Colors.white),
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const IAConfigScreen())),
      );
}

class IAConfigScreen extends StatefulWidget {
  const IAConfigScreen({super.key});

  @override
  State<IAConfigScreen> createState() => _IAConfigScreenState();
}

class _IAConfigScreenState extends State<IAConfigScreen> {
  final _chave = TextEditingController();
  bool _ocupado = false;
  bool _mostrar = false;
  String? _resultado;
  bool _ok = false;

  @override
  void initState() {
    super.initState();
    Gemini.i.carregar().then((_) {
      if (mounted) setState(() => _chave.text = Gemini.i.chave ?? '');
    });
  }

  @override
  void dispose() {
    _chave.dispose();
    super.dispose();
  }

  Future<void> _testar() async {
    setState(() {
      _ocupado = true;
      _resultado = null;
    });
    try {
      await Gemini.i.salvar(chave: _chave.text);
      final r = await Gemini.i.testar();
      _ok = true;
      _resultado = 'Conectado. Resposta do ${Gemini.i.modeloAtual.nome}: "$r"';
    } catch (e) {
      _ok = false;
      _resultado = '$e'.replaceFirst('Exception: ', '');
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = Gemini.i;
    final cs = Theme.of(context).colorScheme;
    return PaginaPainel(
      tituloBarra: 'Inteligência artificial',
      painel: Painel(
        sobretitulo: 'Google Gemini',
        titulo: g.configurado ? g.modeloAtual.nome : 'IA não configurada',
        subtitulo: 'Plano gratuito · ${g.pedidosHoje} pedido(s) hoje neste aparelho',
      ),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Card(
                color: Cores.ambar.withValues(alpha: 0.15),
                child: const Padding(
                  padding: EdgeInsets.all(14),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(Icons.privacy_tip_rounded, color: Cores.ambar),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Plano gratuito do Gemini: o Google pode guardar e usar as fotos e textos enviados '
                        'para melhorar os produtos dele, inclusive com revisão humana. Evite enviar fotos '
                        'com pessoas, documentos ou dados pessoais de clientes.',
                      ),
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 20),
              Text('CHAVE DA API', style: Theme.of(context).textTheme.labelLarge?.copyWith(letterSpacing: 1.2)),
              const SizedBox(height: 8),
              TextField(
                controller: _chave,
                obscureText: !_mostrar,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  hintText: 'Cole aqui a chave do Google AI Studio',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: Icon(_mostrar ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _mostrar = !_mostrar),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text('MODELO', style: Theme.of(context).textTheme.labelLarge?.copyWith(letterSpacing: 1.2)),
              const SizedBox(height: 4),
              for (final m in modelosIA)
                RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  value: m.id,
                  groupValue: g.modelo,
                  onChanged: _ocupado
                      ? null
                      : (v) async {
                          await g.salvar(modelo: v);
                          setState(() {});
                        },
                  title: Text(m.nome),
                  subtitle: Text(m.descricao),
                ),
              const SizedBox(height: 12),
              if (_ocupado) const LinearProgressIndicator(),
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                onPressed: _ocupado ? null : _testar,
                icon: const Icon(Icons.wifi_tethering_rounded),
                label: const Text('Salvar e testar conexão'),
              ),
              if (_resultado != null) ...[
                const SizedBox(height: 12),
                Card(
                  color: (_ok ? Cores.verde : Cores.vermelho).withValues(alpha: 0.10),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(children: [
                      Icon(_ok ? Icons.check_circle_rounded : Icons.error_rounded,
                          color: _ok ? Cores.verde : Cores.vermelho),
                      const SizedBox(width: 10),
                      Expanded(child: Text(_resultado!)),
                    ]),
                  ),
                ),
              ],
              if (g.configurado) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  onPressed: _ocupado
                      ? null
                      : () async {
                          if (await confirmar(context, 'Apagar a chave?',
                              'A IA deixa de funcionar neste aparelho até você colar uma chave de novo.',
                              ok: 'Apagar')) {
                            await g.apagarChave();
                            setState(() {
                              _chave.clear();
                              _resultado = null;
                            });
                          }
                        },
                  icon: const Icon(Icons.key_off_rounded),
                  label: const Text('Apagar chave deste aparelho'),
                ),
              ],
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BibliotecaIAScreen())),
                icon: const Icon(Icons.auto_stories_rounded),
                label: const Text('Biblioteca da IA (o que ela aprendeu)'),
              ),
              const SizedBox(height: 24),
              Text('COMO OBTER A CHAVE',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(letterSpacing: 1.2)),
              const SizedBox(height: 8),
              Text(
                '1. Abra aistudio.google.com com sua conta Google.\n'
                '2. Toque em "Get API key" e crie uma chave.\n'
                '3. Não precisa cadastrar cartão: a chave já funciona no plano gratuito.\n'
                '4. Copie a chave e cole acima. Ela fica só neste aparelho; no notebook é preciso colar de novo.\n'
                'Os limites de uso do plano gratuito aparecem em aistudio.google.com/rate-limit.',
                style: TextStyle(color: cs.onSurfaceVariant, height: 1.5),
              ),
            ]),
          ),
        ),
      ],
    );
  }
}
