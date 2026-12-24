import 'dart:convert';

import '../db.dart';
import 'estilo.dart';
import 'gemini.dart';

const _papel = 'Você é um engenheiro civil brasileiro experiente em inspeção predial (ABNT NBR 16747 e '
    'normas do IBAPE), ajudando o Eng. Fernando Bacelar. Escreva em português do Brasil.\n\n'
    '$estiloIA';

String _limpar(String s) {
  var t = s.trim();
  if (t.startsWith('```')) t = t.replaceAll(RegExp(r'^```[a-z]*|```$'), '').trim();
  if (t.length > 1 && t.startsWith('"') && t.endsWith('"')) t = t.substring(1, t.length - 1).trim();
  return t;
}

// ------------------------------------------------------------ etapa 4

/// Passa o ditado a limpo: corrige o reconhecimento de voz e reescreve em
/// linguagem técnica, sem inventar fatos.
Future<String> passarALimpo(String texto, {required String campo, String local = ''}) async {
  final oQue = campo == 'recomendacao'
      ? 'a RECOMENDAÇÃO TÉCNICA de correção (comece com "Recomenda-se")'
      : 'a DESCRIÇÃO TÉCNICA da manifestação patológica';
  final r = await Gemini.i.gerar([
    {
      'text': '$_papel\n\n'
          'O texto abaixo foi ditado em campo e transcrito pelo reconhecimento de voz do celular; pode ter '
          'palavras trocadas, falta de pontuação e linguagem informal. Reescreva como $oQue para o '
          'relatório de inspeção predial.\n'
          'Regras: corrija erros de transcrição pelo contexto; mantenha todos os fatos, '
          'locais e medidas, cortando só repetições e enchimento; NÃO acrescente '
          'fatos, medidas, causas ou locais que não estejam no texto; no máximo 2 frases curtas, salvo se for preciso mais para não perder um fato; responda apenas com o '
          'texto final, sem aspas e sem comentários.\n'
          '${local.isEmpty ? '' : 'Local: $local.\n'}'
          'Texto ditado: """$texto"""'
    }
  ], config: {
    'temperature': 0.2
  });
  final t = _limpar(r);
  if (t.isEmpty) throw const ErroIA('O Gemini devolveu um texto vazio. Tente de novo.');
  return t;
}

// ------------------------------------------------------------ etapa 5

class AvisoIA {
  final int itemId;
  final String aviso;
  const AvisoIA(this.itemId, this.aviso);
}

/// Um item para a revisão, com o caminho (área › ambiente).
typedef ItemRevisao = ({int id, String local, Item item});

/// Revisa o conjunto de patologias e aponta incoerências.
Future<List<AvisoIA>> revisarCoerencia(List<ItemRevisao> itens) async {
  if (itens.isEmpty) return const [];
  String corta(String s, int n) => s.length > n ? '${s.substring(0, n)}…' : s;
  final lista = StringBuffer();
  for (final x in itens) {
    final it = x.item;
    final onde = [if (it.piso) 'piso', if (it.parede) 'parede', if (it.teto) 'teto'].join('/');
    lista.writeln('#${x.id} | ${x.local} | onde: ${onde.isEmpty ? '-' : onde} | '
        'descrição: ${corta(it.descricao.trim(), 300)} | recomendação: ${corta(it.recomendacao.trim(), 250)} | '
        'criticidade: ${it.criticidade.isEmpty ? '(vazia)' : it.criticidade} | '
        'prazo: ${it.prazo.isEmpty ? '(vazio)' : it.prazo}');
  }
  final r = await Gemini.i.gerar([
    {
      'text': '$_papel\n\n'
          'Revise as patologias de um relatório de inspeção predial e aponte SÓ problemas reais, por exemplo:\n'
          '- criticidade incompatível com a descrição (ex.: fissura estrutural, risco elétrico ou de queda '
          'marcados como Mínima; problema estético marcado como Crítica);\n'
          '- prazo incoerente com a criticidade (ex.: Crítica com 6 ou 12 meses; Mínima como Imediato);\n'
          '- recomendação que não corrige o problema descrito, ou genérica demais;\n'
          '- itens repetidos (mesma patologia no mesmo local registrada duas vezes);\n'
          '- erros de português ou de digitação que ficariam feios no relatório.\n'
          'Critérios: Crítica = risco à segurança/saúde, ao meio ambiente, perda severa de desempenho ou '
          'dano estrutural; Média = perda parcial de desempenho, deterioração progressiva sem risco '
          'imediato; Mínima = impacto pequeno, estético ou de manutenção rotineira.\n'
          'Para cada problema, um aviso de 1 frase curta dizendo o que ajustar. Use o número do item '
          '(#). Se estiver tudo coerente, devolva a lista vazia.\n\n'
          'Patologias:\n$lista'
    }
  ], config: {
    'temperature': 0.2,
    'responseMimeType': 'application/json',
    'responseSchema': {
      'type': 'OBJECT',
      'properties': {
        'avisos': {
          'type': 'ARRAY',
          'items': {
            'type': 'OBJECT',
            'properties': {
              'item': {'type': 'INTEGER'},
              'aviso': {'type': 'STRING'},
            },
            'required': ['item', 'aviso'],
          },
        },
      },
      'required': ['avisos'],
    },
  });
  try {
    final j = jsonDecode(_limpar(r)) as Map<String, dynamic>;
    final ids = itens.map((e) => e.id).toSet();
    return [
      for (final a in (j['avisos'] as List? ?? const []).cast<Map<String, dynamic>>())
        if (ids.contains((a['item'] as num?)?.toInt()) && ((a['aviso'] as String?) ?? '').trim().isNotEmpty)
          AvisoIA((a['item'] as num).toInt(), (a['aviso'] as String).trim()),
    ];
  } catch (_) {
    throw const ErroIA('A resposta do Gemini veio num formato inesperado. Tente de novo.', temporario: true);
  }
}

// ------------------------------------------------------------ etapa 6

/// Escreve o parecer (conclusão) de uma área para o relatório.
Future<String> escreverParecer(int areaId) async {
  final area = await Db.i.area(areaId);
  final obra = await Db.i.obra(area.obraId);
  final linhas = StringBuffer();
  var total = 0;
  for (final a in await Db.i.ambientes(areaId)) {
    final itens = await Db.i.itens(a.id);
    if (itens.isEmpty) {
      linhas.writeln('- Ambiente ${a.nome}: ${a.semPatologias ? 'sem patologias' : 'não inspecionado'}');
    }
    for (final it in itens) {
      total++;
      linhas.writeln('- Ambiente ${a.nome}: ${it.descricao.trim()} '
          '(criticidade: ${it.criticidade.isEmpty ? 'não definida' : it.criticidade}; '
          'prazo: ${it.prazo.isEmpty ? 'não definido' : it.prazo}; recomendação: ${it.recomendacao.trim()})');
    }
  }
  final r = await Gemini.i.gerar([
    {
      'text': '$_papel\n\n'
          'Escreva a CONCLUSÃO (parecer técnico) da área vistoriada "${area.nome}" da obra "${obra.nome}", '
          'para o relatório de inspeção predial. Um parágrafo de 3 a 4 frases curtas: '
          'situação geral, quantidade de patologias e como se distribuem por criticidade, os pontos que '
          'exigem prioridade (Críticas e prazos Imediato/1 mês) e a recomendação geral de manutenção.\n'
          'Regras: use só as informações abaixo, sem inventar; não liste item por item; não cite normas '
          'por número; não assine; responda apenas com o texto, sem título e sem aspas.\n\n'
          'Patologias registradas ($total):\n$linhas'
    }
  ], config: {
    'temperature': 0.4
  });
  final t = _limpar(r);
  if (t.isEmpty) throw const ErroIA('O Gemini devolveu um texto vazio. Tente de novo.');
  return t;
}
