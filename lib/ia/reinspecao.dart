import 'dart:convert';
import 'dart:io';

import '../db.dart';
import '../marcacao.dart';
import 'estilo.dart';
import 'gemini.dart';

/// Sugestão da IA para uma patologia na reinspeção (o engenheiro confirma).
class SugestaoReinsp {
  final String situacao;
  final String justificativa;
  const SugestaoReinsp(this.situacao, this.justificativa);
}

const _instrucoes = '''
Você é um engenheiro civil brasileiro experiente em inspeção predial, ajudando o
Eng. Fernando Bacelar numa REINSPEÇÃO: voltar ao imóvel para conferir se uma patologia
registrada na vistoria original foi corrigida.

Compare as fotos ANTES (vistoria original) com as fotos DEPOIS (reinspeção) e diga a situação:
- "Corrigida": a patologia não aparece mais e o serviço parece bem executado.
- "Parcial": houve intervenção, mas a correção está incompleta ou ainda há sinais da patologia.
- "Pendente": nada foi feito ou a patologia continua igual (ou piorou).

Regras:
- Português do Brasil, no estilo indicado abaixo.
- "justificativa": 1 frase curta com o que se vê nas fotos DEPOIS em relação ao ANTES
  (vai como observação da reinspeção). Não invente o que não aparece nas fotos.
- Se as fotos não permitirem concluir (ângulo diferente, pouca nitidez), escolha a opção mais
  provável e diga na justificativa que é preciso conferir no local.
- Setas, círculos e textos coloridos sobre as fotos foram desenhados pelo engenheiro para
  apontar o ponto da patologia.

$estiloIA''';

/// Pede ao Gemini para comparar as fotos de antes e depois de uma patologia.
Future<SugestaoReinsp> compararReinspecao(EntradaReinsp e) async {
  Future<List<List<int>>> ler(List<Foto> fotos) async {
    final r = <List<int>>[];
    for (final f in fotos) {
      if (r.length >= 2) break;
      if (await File(f.caminho).exists()) r.add(await lerFotoComMarcas(f.caminho, f.marcacoes));
    }
    return r;
  }

  final antes = await ler(e.item.fotos);
  final depois = await ler(e.fotosNovas);
  if (depois.isEmpty) throw const ErroIA('Tire a foto da reinspeção antes de pedir a comparação.');
  if (antes.isEmpty) throw const ErroIA('Esta patologia não tem foto na vistoria original para comparar.');

  Map<String, Object?> imagem(List<int> b) => {
        'inlineData': {'mimeType': 'image/jpeg', 'data': base64Encode(b)}
      };

  final it = e.item;
  final resposta = await Gemini.i.gerar([
    {
      'text': '$_instrucoes\n'
          'Local: ${e.area} > ${e.ambiente}.\n'
          'Patologia registrada: "${it.descricao}"\n'
          'Recomendação dada: "${it.recomendacao}"\n'
          'Criticidade: ${it.criticidade.isEmpty ? '-' : it.criticidade}.\n'
          '${e.observacao.trim().isEmpty ? '' : 'Anotação do engenheiro na reinspeção: "${e.observacao.trim()}"\n'}'
    },
    {'text': 'Fotos ANTES (vistoria original):'},
    for (final b in antes) imagem(b),
    {'text': 'Fotos DEPOIS (reinspeção):'},
    for (final b in depois) imagem(b),
  ], config: {
    'temperature': 0.2,
    'responseMimeType': 'application/json',
    'responseSchema': {
      'type': 'OBJECT',
      'properties': {
        'situacao': {
          'type': 'STRING',
          'enum': ['Corrigida', 'Parcial', 'Pendente']
        },
        'justificativa': {'type': 'STRING'},
      },
      'required': ['situacao', 'justificativa'],
      'propertyOrdering': ['situacao', 'justificativa'],
    },
  });
  try {
    var t = resposta.trim();
    if (t.startsWith('```')) t = t.replaceAll(RegExp(r'^```(json)?|```$'), '').trim();
    final j = jsonDecode(t) as Map<String, dynamic>;
    final s = (j['situacao'] as String?) ?? '';
    return SugestaoReinsp(situacoesReinsp.contains(s) ? s : 'Pendente', ((j['justificativa'] as String?) ?? '').trim());
  } catch (_) {
    throw const ErroIA('A resposta do Gemini veio num formato inesperado. Tente de novo.', temporario: true);
  }
}
