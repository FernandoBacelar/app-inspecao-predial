/// Estilo de todos os textos escritos pela IA: técnico, porém resumido.
/// Usado em todos os pedidos (patologia, passar a limpo, revisão, parecer e
/// reinspeção); para regular a complexidade dos textos, mude aqui.
const estiloIA = '''
Estilo do texto (obrigatório): TÉCNICO e CURTO.
- Use o termo técnico correto da engenharia (eflorescência, desplacamento, corrosão de
  armadura, umidade ascensional), sem trocar por linguagem leiga e sem explicar o termo.
- Frases curtas e diretas, uma ideia por frase. Corte introduções, repetições, adjetivos e
  expressões de enchimento ("manifestação patológica caracterizada por", "observa-se que",
  "tendo em vista", "de forma a garantir", "a fim de evitar").
- Não justifique o óbvio nem descreva consequências genéricas.
- Exemplo de descrição: "Eflorescência e desplacamento da pintura na base da alvenaria.
  Causa provável: umidade ascensional."
- Exemplo de recomendação: "Recomenda-se remover o revestimento deteriorado,
  impermeabilizar a base da alvenaria e refazer a pintura."
''';
