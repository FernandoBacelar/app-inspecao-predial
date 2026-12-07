import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../db.dart';

/// Modelos do Gemini que o app oferece (id da API, nome, preço US$ por 1M tokens entrada/saída).
class ModeloIA {
  final String id, nome, descricao;
  final double entrada, saida;
  const ModeloIA(this.id, this.nome, this.descricao, this.entrada, this.saida);
}

const modelosIA = [
  ModeloIA('gemini-3.5-flash', 'Gemini 3.5 Flash', 'Equilíbrio entre qualidade e custo', 1.50, 9.00),
  ModeloIA('gemini-3.1-pro-preview', 'Gemini 3.1 Pro (preview)', 'Análise mais cuidadosa, mais cara', 2.00, 12.00),
  ModeloIA('gemini-3.1-flash-lite', 'Gemini 3.1 Flash-Lite', 'O mais barato, respostas mais simples', 0.25, 1.50),
];

/// Configuração e acesso à API do Gemini.
/// A chave fica só neste aparelho (arquivo ia.json na pasta de dados do app),
/// nunca no APK nem no Google Drive.
class Gemini {
  Gemini._();
  static final Gemini i = Gemini._();

  String? chave;
  String modelo = modelosIA.first.id;
  double gastoUsd = 0;
  bool _carregado = false;

  File get _arquivo => File(p.join(Db.i.base.path, 'ia.json'));

  bool get configurado => (chave ?? '').isNotEmpty;

  ModeloIA get modeloAtual => modelosIA.firstWhere((m) => m.id == modelo, orElse: () => modelosIA.first);

  Future<void> carregar() async {
    if (_carregado) return;
    _carregado = true;
    try {
      final j = jsonDecode(await _arquivo.readAsString()) as Map<String, dynamic>;
      chave = j['chave'] as String?;
      modelo = (j['modelo'] as String?) ?? modelo;
      gastoUsd = ((j['gasto_usd'] as num?) ?? 0).toDouble();
    } catch (_) {}
  }

  Future<void> salvar({String? chave, String? modelo}) async {
    if (chave != null) this.chave = chave.trim();
    if (modelo != null) this.modelo = modelo;
    await _arquivo.writeAsString(jsonEncode({'chave': this.chave, 'modelo': this.modelo, 'gasto_usd': gastoUsd}));
  }

  Future<void> apagarChave() async {
    chave = null;
    await salvar();
  }

  /// Chamada básica: envia partes (texto e/ou imagens) e devolve o texto da resposta.
  Future<String> gerar(List<Map<String, Object?>> partes, {Map<String, Object?>? config}) async {
    if (!configurado) throw Exception('Chave do Gemini não configurada.');
    final uri = Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$modelo:generateContent');
    final http.Response r;
    try {
      r = await http
          .post(uri,
              headers: {'Content-Type': 'application/json', 'x-goog-api-key': chave!},
              body: jsonEncode({
                'contents': [
                  {'role': 'user', 'parts': partes}
                ],
                if (config != null) 'generationConfig': config,
              }))
          .timeout(const Duration(seconds: 90));
    } on SocketException {
      throw Exception('Sem internet.');
    }
    if (r.statusCode != 200) {
      String msg = r.body;
      try {
        msg = ((jsonDecode(r.body) as Map)['error'] as Map)['message'] as String;
      } catch (_) {}
      throw Exception(switch (r.statusCode) {
        400 when msg.contains('API key') => 'Chave inválida. Confira a chave copiada do Google AI Studio.',
        403 => 'Chave sem permissão: $msg',
        404 => 'Modelo não encontrado: $modelo',
        429 => 'Limite de uso atingido. Tente de novo em instantes ou confira o faturamento no AI Studio.',
        _ => 'Erro ${r.statusCode} do Gemini: $msg',
      });
    }
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    _contarGasto(j['usageMetadata'] as Map<String, dynamic>?);
    final cands = (j['candidates'] as List?) ?? const [];
    if (cands.isEmpty) throw Exception('O Gemini não devolveu resposta.');
    final parts = (((cands.first as Map)['content'] as Map?)?['parts'] as List?) ?? const [];
    return parts.map((e) => (e as Map)['text'] ?? '').join().trim();
  }

  void _contarGasto(Map<String, dynamic>? u) {
    if (u == null) return;
    final ent = (u['promptTokenCount'] as num?) ?? 0;
    final sai = ((u['candidatesTokenCount'] as num?) ?? 0) + ((u['thoughtsTokenCount'] as num?) ?? 0);
    final m = modeloAtual;
    gastoUsd += ent * m.entrada / 1e6 + sai * m.saida / 1e6;
    salvar();
  }

  /// Teste de conexão: pede uma resposta curtíssima.
  Future<String> testar() => gerar([
        {'text': 'Responda apenas: OK, conectado.'}
      ]);
}
