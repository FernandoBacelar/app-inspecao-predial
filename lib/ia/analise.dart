import 'dart:convert';
import 'dart:io';

import '../db.dart';
import '../marcacao.dart';
import 'biblioteca.dart';
import 'estilo.dart';
import 'gemini.dart';

/// O que a IA sugere para uma patologia. Nada disso entra no item sozinho:
/// o engenheiro aceita (campo a campo ou tudo) ou descarta.
class SugestaoIA {
  final String descricao, recomendacao, criticidade, prazo, observacao;
  final bool piso, parede, teto;

  const SugestaoIA({
    required this.descricao,
    required this.recomendacao,
    required this.criticidade,
    required this.prazo,
    required this.piso,
    required this.parede,
    required this.teto,
    this.observacao = '',
  });

  factory SugestaoIA.fromJson(Map<String, dynamic> j) {
    String s(String k) => ((j[k] as String?) ?? '').trim();
    final crit = s('criticidade');
    return SugestaoIA(
      descricao: s('descricao'),
      recomendacao: s('recomendacao'),
      criticidade: criticidades.contains(crit) ? crit : '',
      prazo: s('prazo'),
      piso: j['piso'] == true,
      parede: j['parede'] == true,
      teto: j['teto'] == true,
      observacao: s('observacao'),
    );
  }

  Map<String, Object?> toJson() => {
        'descricao': descricao,
        'recomendacao': recomendacao,
        'criticidade': criticidade,
        'prazo': prazo,
        'piso': piso,
        'parede': parede,
        'teto': teto,
        'observacao': observacao,
      };
}

/// Máximo de fotos enviadas por patologia.
const maxFotosIA = 3;

const _instrucoes = '''
Você é um engenheiro civil brasileiro experiente em inspeção predial (ABNT NBR 16747 e
normas do IBAPE), ajudando o Eng. Fernando Bacelar a preencher o registro de UMA patologia
de uma vistoria. Analise as fotos (e o ditado, se houver) e sugira os campos do registro.

Regras:
- Escreva em português do Brasil, no estilo indicado abaixo.
- "descricao": o que é a patologia, onde está e a causa provável, quando evidente.
  No máximo 2 frases e cerca de 25 palavras. Se houver ditado, ele é a fonte
  principal: corrija erros do reconhecimento de voz e passe para linguagem técnica, SEM
  inventar fatos que não estejam no ditado nem visíveis nas fotos.
- "piso", "parede", "teto": marque true onde a patologia está (pode ser mais de um).
- "recomendacao": serviço de correção recomendado, começando com "Recomenda-se".
  1 frase, cerca de 25 palavras, só com as etapas principais do serviço.
- "criticidade":
  * "Crítica": risco à segurança ou à saúde dos usuários, risco ao meio ambiente, perda
    severa de desempenho ou de funcionalidade, ou dano estrutural.
  * "Média": perda parcial de desempenho ou funcionalidade, deterioração que tende a
    progredir, sem risco imediato.
  * "Mínima": impacto pequeno, essencialmente estético ou de manutenção rotineira.
- "prazo": um destes: Imediato, 1 mês, 3 meses, 6 meses, 12 meses. Coerente com a criticidade.
- "observacao": só se precisar avisar algo (foto pouco nítida, dúvida, conferir no local),
  em 1 frase curta; senão, deixe vazio.
- Setas, círculos, retângulos, traços e textos coloridos desenhados sobre as fotos foram
  feitos pelo engenheiro para apontar a patologia: concentre a análise nesses pontos.
- Se as fotos não mostrarem patologia clara, diga isso na observação e faça a melhor
  sugestão possível com o que houver.

$estiloIA''';

Map<String, Object?> _formato() => {
      'type': 'OBJECT',
      'properties': {
        'descricao': {'type': 'STRING'},
        'piso': {'type': 'BOOLEAN'},
        'parede': {'type': 'BOOLEAN'},
        'teto': {'type': 'BOOLEAN'},
        'recomendacao': {'type': 'STRING'},
        'criticidade': {'type': 'STRING', 'enum': criticidades},
        'prazo': {'type': 'STRING', 'enum': prazosSugeridos},
        'observacao': {'type': 'STRING'},
      },
      'required': ['descricao', 'piso', 'parede', 'teto', 'recomendacao', 'criticidade', 'prazo', 'observacao'],
      'propertyOrdering': ['descricao', 'piso', 'parede', 'teto', 'recomendacao', 'criticidade', 'prazo', 'observacao'],
    };

/// Pede ao Gemini a análise de uma patologia (fotos + ditado).
Future<SugestaoIA> analisarItem(int itemId, {List<int>? fotos}) async {
  final it = await Db.i.item(itemId);
  final amb = await Db.i.ambiente(it.ambienteId);
  final area = await Db.i.area(amb.areaId);

  final escolhidas = fotos == null ? it.fotos : it.fotos.where((f) => fotos.contains(f.id)).toList();
  final imagens = <List<int>>[];
  for (final f in escolhidas) {
    if (imagens.length >= maxFotosIA) break;
    if (await File(f.caminho).exists()) imagens.add(await lerFotoComMarcas(f.caminho, f.marcacoes));
  }
  final ditado = it.descricao.trim();
  if (imagens.isEmpty && ditado.isEmpty) {
    throw const ErroIA('Tire uma foto ou dite a descrição antes de pedir a sugestão.');
  }

  // Exemplos de estilo: primeiro os aprovados na biblioteca (os mais parecidos
  // com o ditado), depois as patologias completas mais recentes.
  final exemplos = <Map<String, Object?>>[
    for (final e in await BibliotecaIA.i.exemplos('$ditado ${amb.nome}', n: 4))
      {'descricao': e.descricao, 'recomendacao': e.recomendacao, 'criticidade': e.criticidade, 'prazo': e.prazo},
  ];
  for (final e in await Db.i.exemplosEstilo(excetoItem: itemId, limite: 4)) {
    if (exemplos.length >= 7) break;
    if (!exemplos.any((x) => x['descricao'] == e['descricao'])) exemplos.add(e);
  }
  final texto = StringBuffer(_instrucoes)
    ..writeln()
    ..writeln('Local: área "${area.nome}", ambiente "${amb.nome}".')
    ..writeln(ditado.isEmpty ? 'Ditado: (nenhum)' : 'Ditado do engenheiro: "$ditado"')
    ..writeln(it.observacao.trim().isEmpty
        ? ''
        : 'Observações do engenheiro (contexto; não repita na descrição): "${it.observacao.trim()}"')
    ..writeln(imagens.isEmpty ? 'Fotos: nenhuma (use só o ditado).' : 'Fotos: ${imagens.length} em anexo.');
  if (exemplos.isNotEmpty) {
    texto
      ..writeln()
      ..writeln('Exemplos de registros já feitos pelo engenheiro (imite o vocabulário, não o conteúdo '
          'nem o tamanho; se forem longos, escreva mais curto que eles):');
    for (final e in exemplos) {
      texto.writeln('- Descrição: ${e['descricao']} | Recomendação: ${e['recomendacao']} | '
          'Criticidade: ${e['criticidade']} | Prazo: ${e['prazo']}');
    }
  }

  final resposta = await Gemini.i.gerar([
    {'text': texto.toString()},
    for (final b in imagens)
      {
        'inlineData': {'mimeType': 'image/jpeg', 'data': base64Encode(b)}
      },
  ], config: {
    'temperature': 0.3,
    'responseMimeType': 'application/json',
    'responseSchema': _formato(),
  });

  try {
    var t = resposta.trim();
    if (t.startsWith('```')) t = t.replaceAll(RegExp(r'^```(json)?|```$'), '').trim();
    return SugestaoIA.fromJson(jsonDecode(t) as Map<String, dynamic>);
  } catch (_) {
    throw const ErroIA('A resposta do Gemini veio num formato inesperado. Tente de novo.', temporario: true);
  }
}
