import '../db.dart';
import 'biblioteca.dart';
import 'fila.dart';

/// Aplica a sugestão pronta da IA numa patologia e tira o pedido da fila.
/// [soVazios]: preenche só os campos que ainda estão vazios.
/// Retorna false se não havia sugestão pronta.
Future<bool> aplicarSugestao(int itemId, {required bool soVazios}) async {
  final ped = FilaIA.i.pedido(itemId);
  final s = ped?.sugestao;
  if (ped?.situacao != SituacaoIA.pronta || s == null) return false;
  final it = await Db.i.item(itemId);
  bool trocar(String atual) => !soVazios || atual.trim().isEmpty;
  if (trocar(it.descricao) && s.descricao.isNotEmpty) it.descricao = s.descricao;
  if (trocar(it.recomendacao) && s.recomendacao.isNotEmpty) it.recomendacao = s.recomendacao;
  if (trocar(it.criticidade) && s.criticidade.isNotEmpty) it.criticidade = s.criticidade;
  if (trocar(it.prazo) && s.prazo.isNotEmpty) it.prazo = s.prazo;
  if (!soVazios || (!it.piso && !it.parede && !it.teto)) {
    it.piso = s.piso;
    it.parede = s.parede;
    it.teto = s.teto;
  }
  await Db.i.salvarItem(it);
  await BibliotecaIA.i.adicionar(it);
  await FilaIA.i.descartar(itemId);
  return true;
}
