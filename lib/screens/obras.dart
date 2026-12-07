import 'package:flutter/material.dart';

import '../db.dart';
import '../widgets/comum.dart';
import 'areas.dart';

class ObrasScreen extends StatefulWidget {
  const ObrasScreen({super.key});

  @override
  State<ObrasScreen> createState() => _ObrasScreenState();
}

class _ObrasScreenState extends State<ObrasScreen> {
  List<Obra>? _obras;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final o = await Db.i.obras();
    if (mounted) setState(() => _obras = o);
  }

  Future<void> _nova() async {
    final nome = await pedirNome(context, titulo: 'Nova obra / condomínio');
    if (nome == null) return;
    final id = await Db.i.criarObra(nome);
    await _carregar();
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => AreasScreen(obraId: id)));
    _carregar();
  }

  Future<void> _menu(Obra o) async {
    final acao = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(o.nome, style: const TextStyle(fontWeight: FontWeight.bold))),
          ListTile(leading: const Icon(Icons.edit), title: const Text('Renomear'), onTap: () => Navigator.pop(ctx, 'ren')),
          ListTile(leading: const Icon(Icons.delete, color: Colors.red), title: const Text('Excluir obra'), onTap: () => Navigator.pop(ctx, 'del')),
        ]),
      ),
    );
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

  @override
  Widget build(BuildContext context) {
    final obras = _obras;
    return Scaffold(
      appBar: AppBar(title: const Text('Obras')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _nova,
        icon: const Icon(Icons.add),
        label: const Text('Nova obra'),
      ),
      body: obras == null
          ? const Center(child: CircularProgressIndicator())
          : obras.isEmpty
              ? const Vazio(Icons.apartment, 'Nenhuma obra ainda.\nToque em "Nova obra" para começar.')
              : ListView.separated(
                  padding: const EdgeInsets.only(bottom: 96),
                  itemCount: obras.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final o = obras[i];
                    return ListTile(
                      minVerticalPadding: 16,
                      leading: const Icon(Icons.apartment, size: 32),
                      title: Text(o.nome, style: const TextStyle(fontSize: 18)),
                      subtitle: Text('Criada em ${dataCurta(o.criadoEm)}'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        await Navigator.push(context, MaterialPageRoute(builder: (_) => AreasScreen(obraId: o.id)));
                        _carregar();
                      },
                      onLongPress: () => _menu(o),
                    );
                  },
                ),
    );
  }
}
