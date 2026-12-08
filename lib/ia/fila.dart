import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../db.dart';
import 'analise.dart';
import 'gemini.dart';

enum SituacaoIA { naFila, analisando, pronta, erro }

class PedidoIA {
  SituacaoIA situacao;
  SugestaoIA? sugestao;
  String? erro;
  int tentativas;
  /// Fotos escolhidas para a análise (null = as primeiras do item).
  List<int>? fotos;
  PedidoIA(this.situacao, {this.sugestao, this.erro, this.tentativas = 0, this.fotos});
}

/// Fila de análises da IA. Em campo, sem sinal, o pedido fica guardado e roda
/// sozinho quando houver internet (ao abrir/voltar ao app e a cada 3 minutos).
/// Fica só neste aparelho (arquivo ia_fila.json), não vai para o Google Drive.
class FilaIA with WidgetsBindingObserver {
  FilaIA._();
  static final FilaIA i = FilaIA._();

  /// Aumenta a cada mudança (telas se redesenham).
  final ValueNotifier<int> mudou = ValueNotifier(0);

  final Map<int, PedidoIA> _pedidos = {};
  bool _rodando = false;
  Timer? _periodico;

  static const _maxTentativas = 5;

  File get _arquivo => File(p.join(Db.i.base.path, 'ia_fila.json'));

  PedidoIA? pedido(int itemId) => _pedidos[itemId];

  Future<void> iniciar() async {
    await Gemini.i.carregar();
    try {
      final j = jsonDecode(await _arquivo.readAsString()) as Map<String, dynamic>;
      j.forEach((k, v) {
        final m = v as Map<String, dynamic>;
        var s = SituacaoIA.values.byName(m['situacao'] as String);
        if (s == SituacaoIA.analisando) s = SituacaoIA.naFila;
        _pedidos[int.parse(k)] = PedidoIA(
          s,
          sugestao: m['sugestao'] == null ? null : SugestaoIA.fromJson(m['sugestao'] as Map<String, dynamic>),
          erro: m['erro'] as String?,
          tentativas: (m['tentativas'] as int?) ?? 0,
          fotos: (m['fotos'] as List?)?.cast<int>(),
        );
      });
    } catch (_) {}
    WidgetsBinding.instance.addObserver(this);
    _periodico = Timer.periodic(const Duration(minutes: 3), (_) => processar());
    processar();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) processar();
  }

  Future<void> _salvar() async {
    mudou.value++;
    try {
      await _arquivo.writeAsString(jsonEncode({
        for (final e in _pedidos.entries)
          '${e.key}': {
            'situacao': e.value.situacao.name,
            'sugestao': e.value.sugestao?.toJson(),
            'erro': e.value.erro,
            'tentativas': e.value.tentativas,
            if (e.value.fotos != null) 'fotos': e.value.fotos,
          }
      }));
    } catch (_) {}
  }

  /// Pede (ou repete) a análise de um item.
  Future<void> pedir(int itemId, {List<int>? fotos}) async {
    _pedidos[itemId] = PedidoIA(SituacaoIA.naFila, fotos: fotos);
    await _salvar();
    await processar();
  }

  /// Coloca na fila sem esperar (para pedidos em lote; chame processar() depois).
  Future<void> enfileirar(int itemId, {List<int>? fotos}) async {
    _pedidos[itemId] = PedidoIA(SituacaoIA.naFila, fotos: fotos);
    await _salvar();
  }

  /// Tira o item da fila / descarta a sugestão.
  Future<void> descartar(int itemId) async {
    if (_pedidos.remove(itemId) != null) await _salvar();
  }

  Future<void> processar() async {
    if (_rodando || !Gemini.i.configurado) return;
    _rodando = true;
    var primeiro = true; // false = acabou de fazer um pedido: espera antes do próximo
    try {
      while (true) {
        final proximo = _pedidos.entries.where((e) => e.value.situacao == SituacaoIA.naFila).firstOrNull;
        if (proximo == null) break;
        // intervalo entre pedidos: o plano gratuito limita os pedidos por minuto
        if (!primeiro) {
          await Future<void>.delayed(const Duration(seconds: 6));
          primeiro = true; // reavalia a fila (o pedido pode ter sido cancelado)
          continue;
        }
        primeiro = false;
        final id = proximo.key;
        final ped = proximo.value;
        ped.situacao = SituacaoIA.analisando;
        await _salvar();
        try {
          ped.sugestao = await analisarItem(id, fotos: ped.fotos);
          ped.situacao = SituacaoIA.pronta;
          ped.erro = null;
          await _salvar();
        } on StateError {
          _pedidos.remove(id); // o item foi apagado
          await _salvar();
        } on ErroIA catch (e) {
          ped.erro = e.mensagem;
          ped.tentativas++;
          final tentarDepois = e.temporario && ped.tentativas < _maxTentativas;
          ped.situacao = tentarDepois ? SituacaoIA.naFila : SituacaoIA.erro;
          await _salvar();
          if (tentarDepois) break; // sem internet / ocupado: espera a próxima rodada
        } catch (e) {
          ped.erro = '$e';
          ped.situacao = SituacaoIA.erro;
          await _salvar();
        }
      }
    } finally {
      _rodando = false;
    }
  }

  void dispose() => _periodico?.cancel();
}
