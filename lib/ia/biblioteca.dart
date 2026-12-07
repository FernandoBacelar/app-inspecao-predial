import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../db.dart';

/// Um registro que o engenheiro aprovou (depois de usar e corrigir a sugestão da IA).
class ExemploIA {
  final String descricao, recomendacao, criticidade, prazo;
  final int quando;
  const ExemploIA(this.descricao, this.recomendacao, this.criticidade, this.prazo, this.quando);

  factory ExemploIA.fromJson(Map<String, dynamic> j) => ExemploIA(
        (j['descricao'] as String?) ?? '',
        (j['recomendacao'] as String?) ?? '',
        (j['criticidade'] as String?) ?? '',
        (j['prazo'] as String?) ?? '',
        (j['quando'] as int?) ?? 0,
      );

  Map<String, Object?> toJson() => {
        'descricao': descricao,
        'recomendacao': recomendacao,
        'criticidade': criticidade,
        'prazo': prazo,
        'quando': quando,
      };
}

/// Biblioteca que aprende: guarda as patologias em que a IA ajudou, na versão
/// final aprovada pelo engenheiro, e usa como exemplo nas próximas sugestões
/// (para a IA escrever do jeito dele). Fica só neste aparelho.
class BibliotecaIA {
  BibliotecaIA._();
  static final BibliotecaIA i = BibliotecaIA._();

  static const _maximo = 300;
  final List<ExemploIA> itens = [];
  bool _carregada = false;

  File get _arquivo => File(p.join(Db.i.base.path, 'biblioteca_ia.json'));

  Future<void> carregar() async {
    if (_carregada) return;
    _carregada = true;
    try {
      final l = jsonDecode(await _arquivo.readAsString()) as List;
      itens.addAll(l.map((e) => ExemploIA.fromJson(e as Map<String, dynamic>)));
    } catch (_) {}
  }

  Future<void> _salvar() async {
    try {
      await _arquivo.writeAsString(jsonEncode([for (final e in itens) e.toJson()]));
    } catch (_) {}
  }

  /// Guarda a versão final de um item (só se estiver completo).
  Future<void> adicionar(Item it) async {
    await carregar();
    final d = it.descricao.trim(), r = it.recomendacao.trim();
    if (d.isEmpty || it.incompleto) return;
    itens.removeWhere((e) => e.descricao == d);
    itens.insert(0, ExemploIA(d, r, it.criticidade, it.prazo.trim(), DateTime.now().millisecondsSinceEpoch));
    if (itens.length > _maximo) itens.removeRange(_maximo, itens.length);
    await _salvar();
  }

  Future<void> remover(ExemploIA e) async {
    itens.remove(e);
    await _salvar();
  }

  Future<void> limpar() async {
    itens.clear();
    await _salvar();
  }

  /// Exemplos para o pedido: os que mais se parecem com o texto (palavras em
  /// comum) e, para completar, os mais recentes.
  Future<List<ExemploIA>> exemplos(String texto, {int n = 5}) async {
    await carregar();
    if (itens.isEmpty) return const [];
    Set<String> palavras(String s) =>
        s.toLowerCase().split(RegExp(r'[^a-zà-ú0-9]+')).where((w) => w.length > 3).toSet();
    final alvo = palavras(texto);
    final ordenados = [...itens];
    if (alvo.isNotEmpty) {
      int nota(ExemploIA e) => palavras(e.descricao).intersection(alvo).length;
      ordenados.sort((a, b) {
        final c = nota(b).compareTo(nota(a));
        return c != 0 ? c : b.quando.compareTo(a.quando);
      });
    }
    return ordenados.take(n).toList();
  }
}
