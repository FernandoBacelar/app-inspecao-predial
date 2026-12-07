import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../db.dart';
import 'gdrive.dart';

enum EstadoSync { semCadastro, desconectado, sincronizando, ok, erro }

/// Sincronia automática com o Google Drive:
/// - ~20 s depois de qualquer alteração;
/// - ao abrir o app e ao voltar para ele;
/// - a cada 5 minutos.
/// Em cada registro vale a alteração mais recente (celular ou notebook).
class Sincronia with WidgetsBindingObserver {
  Sincronia._();
  static final Sincronia i = Sincronia._();

  final ValueNotifier<EstadoSync> estado = ValueNotifier(EstadoSync.desconectado);
  String? erro;
  DateTime? ultima;
  final ValueNotifier<String?> progresso = ValueNotifier(null);

  Timer? _espera;
  Timer? _periodico;
  bool _rodando = false;
  bool _pendente = false;

  GoogleDrive get _od => GoogleDrive.i;

  File get _arqUltima => File(p.join(Db.i.base.path, 'ultima_sincronia.txt'));

  Future<void> iniciar() async {
    await _od.carregar();
    try {
      ultima = DateTime.tryParse(await _arqUltima.readAsString());
    } catch (_) {}
    _atualizarEstadoBase();
    Db.i.mudancasLocais.addListener(agendar);
    WidgetsBinding.instance.addObserver(this);
    _periodico = Timer.periodic(const Duration(minutes: 5), (_) => sincronizar());
    sincronizar();
  }

  void _atualizarEstadoBase() {
    if (!GoogleDrive.configurado) {
      estado.value = EstadoSync.semCadastro;
    } else if (!_od.conectado) {
      estado.value = EstadoSync.desconectado;
    } else if (estado.value != EstadoSync.erro) {
      estado.value = EstadoSync.ok;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) sincronizar();
  }

  /// Chamado a cada alteração local: espera um pouco e sincroniza.
  void agendar() {
    if (!_od.conectado) return;
    _espera?.cancel();
    _espera = Timer(const Duration(seconds: 20), sincronizar);
  }

  Future<void> conectar() async {
    await _od.conectar();
    estado.value = EstadoSync.ok;
    await sincronizar();
  }

  Future<void> desconectar() async {
    await _od.desconectar();
    _atualizarEstadoBase();
  }

  /// Etapa 7: copia obras, patologias e fotos da v1 para a v2 (a v1 não é
  /// alterada). Pode repetir: registros iguais não duplicam (mesmo uuid) e
  /// vale a alteração mais recente.
  Future<String> importarV1() async {
    if (!_od.conectado) throw Exception('Conecte o Google Drive primeiro.');
    if (_rodando) throw Exception('Aguarde a sincronia terminar e tente de novo.');
    _rodando = true;
    var registros = 0, copiadas = 0;
    try {
      progresso.value = 'Lendo dados da v1…';
      final (json, fotos) = await _od.lerCopiaV1();
      registros = await Db.i.importar(jsonDecode(json) as Map<String, dynamic>);
      await Db.i.corrigirNumeracao();
      for (final f in await Db.i.fotosParaSync()) {
        if (f.excluido) continue;
        final arq = File(f.caminho);
        if (await arq.exists()) continue;
        final id = fotos['${f.uuid}.jpg'];
        if (id == null) continue;
        progresso.value = 'Copiando fotos da v1… ${copiadas + 1}';
        final bytes = await _od.baixarArquivo(id);
        if (bytes != null) {
          await arq.parent.create(recursive: true);
          await arq.writeAsBytes(bytes);
          copiadas++;
        }
      }
    } finally {
      progresso.value = null;
      _rodando = false;
    }
    Db.i.mudancasRemotas.value++;
    await sincronizar(); // envia a cópia para a pasta da v2 no Drive
    return registros == 0 && copiadas == 0
        ? 'Nada novo na v1: a v2 já tem tudo.'
        : 'Importado da v1: $registros registro(s) e $copiadas foto(s).';
  }

  Future<void> sincronizar() async {
    if (!GoogleDrive.configurado || !_od.conectado) {
      _atualizarEstadoBase();
      return;
    }
    if (_rodando) {
      _pendente = true;
      return;
    }
    _rodando = true;
    _espera?.cancel();
    estado.value = EstadoSync.sincronizando;
    try {
      await _dados();
      await _fotos();
      ultima = DateTime.now();
      erro = null;
      try {
        await _arqUltima.writeAsString(ultima!.toIso8601String());
      } catch (_) {}
      estado.value = EstadoSync.ok;
    } catch (e) {
      erro = e is SocketException ? 'Sem internet. Tentará de novo mais tarde.' : '$e';
      estado.value = _od.conectado ? EstadoSync.erro : EstadoSync.desconectado;
    } finally {
      progresso.value = null;
      _rodando = false;
      if (_pendente) {
        _pendente = false;
        agendar();
      }
    }
  }

  /// Baixa, junta e devolve o arquivo de dados (repete se outro aparelho gravou no meio).
  Future<void> _dados() async {
    for (var tentativa = 0; tentativa < 4; tentativa++) {
      progresso.value = 'Lendo dados do Google Drive…';
      final (remoto, eTag) = await _od.baixarDados();
      if (remoto != null) {
        await Db.i.importar(jsonDecode(remoto) as Map<String, dynamic>);
      }
      await Db.i.corrigirNumeracao();
      final local = jsonEncode(await Db.i.exportar());
      if (local == remoto) return; // nada novo para enviar
      progresso.value = 'Enviando alterações…';
      if (await _od.enviarDados(local, eTag)) return;
    }
    throw Exception('O outro aparelho está sincronizando ao mesmo tempo. Tentará de novo.');
  }

  /// Envia fotos novas, baixa as que faltam e apaga as excluídas.
  Future<void> _fotos() async {
    final remotas = await _od.listarFotos();
    final locais = await Db.i.fotosParaSync();
    var feitas = 0;
    var baixou = false;
    for (final f in locais) {
      final nome = '${f.uuid}.jpg';
      if (f.excluido) {
        if (remotas.contains(nome)) await _od.excluirFoto(nome);
        continue;
      }
      final arq = File(f.caminho);
      final existe = await arq.exists();
      if (existe && !remotas.contains(nome)) {
        progresso.value = 'Enviando fotos… ${++feitas}';
        await _od.enviarFoto(nome, await arq.readAsBytes());
      } else if (!existe && remotas.contains(nome)) {
        progresso.value = 'Baixando fotos… ${++feitas}';
        final bytes = await _od.baixarFoto(nome);
        if (bytes != null) {
          await arq.parent.create(recursive: true);
          await arq.writeAsBytes(bytes);
          baixou = true;
        }
      }
    }
    if (baixou) Db.i.mudancasRemotas.value++;
  }

  void dispose() {
    _periodico?.cancel();
    _espera?.cancel();
  }
}
