import 'dart:io';

import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Serviço único de reconhecimento de voz (Android nativo, pt-BR).
/// Tenta primeiro o modo offline (pacote pt-BR baixado no celular);
/// se o aparelho recusar, tenta de novo no modo normal.
class Ditado {
  Ditado._();
  static final Ditado i = Ditado._();

  /// Ditado só no celular (no notebook usa-se o teclado).
  static bool get disponivel => Platform.isAndroid || Platform.isIOS;

  final SpeechToText _stt = SpeechToText();
  bool _iniciado = false;
  bool _disponivel = false;

  /// Qual campo está ouvindo agora (null = nenhum).
  final ValueNotifier<Object?> ativo = ValueNotifier(null);

  void Function(String palavras, bool fim)? _onResultado;
  bool _tentouOffline = false;
  String? ultimoErro;

  Future<bool> _iniciar() async {
    if (_iniciado) return _disponivel;
    _iniciado = true;
    _disponivel = await _stt.initialize(onStatus: _status, onError: _erro);
    return _disponivel;
  }

  void _status(String s) {
    if (s == 'done' || s == 'notListening') {
      if (!_stt.isListening) ativo.value = null;
    }
  }

  void _erro(SpeechRecognitionError e) {
    ultimoErro = e.errorMsg;
    final semGravar = e.errorMsg.contains('no_match') || e.errorMsg.contains('speech_timeout');
    if (_tentouOffline && !semGravar && ativo.value != null) {
      // Offline recusado: tenta no modo normal.
      _tentouOffline = false;
      _ouvir(onDevice: false);
      return;
    }
    ativo.value = null;
  }

  Future<String?> iniciar(Object dono, void Function(String palavras, bool fim) onResultado) async {
    if (!await _iniciar()) {
      return 'Reconhecimento de voz indisponível. Verifique a permissão do microfone '
          'e se o pacote de voz pt-BR está instalado.';
    }
    if (_stt.isListening) await _stt.stop();
    _onResultado = onResultado;
    ativo.value = dono;
    _tentouOffline = true;
    await _ouvir(onDevice: true);
    return null;
  }

  Future<void> _ouvir({required bool onDevice}) => _stt.listen(
        onResult: (SpeechRecognitionResult r) => _onResultado?.call(r.recognizedWords, r.finalResult),
        localeId: 'pt_BR',
        listenFor: const Duration(minutes: 2),
        pauseFor: const Duration(seconds: 6),
        listenOptions: SpeechListenOptions(
          partialResults: true,
          onDevice: onDevice,
          listenMode: ListenMode.dictation,
          cancelOnError: true,
        ),
      );

  Future<void> parar() async {
    await _stt.stop();
    ativo.value = null;
  }
}

/// Botão de microfone que dita texto para dentro de um campo.
/// O texto ditado é acrescentado ao final do que já existe.
class BotaoDitado extends StatefulWidget {
  final TextEditingController controller;
  final VoidCallback? onChanged;
  final bool grande;
  const BotaoDitado({super.key, required this.controller, this.onChanged, this.grande = false});

  @override
  State<BotaoDitado> createState() => _BotaoDitadoState();
}

class _BotaoDitadoState extends State<BotaoDitado> {
  final Object _token = Object();
  String _base = '';

  @override
  void dispose() {
    if (Ditado.i.ativo.value == _token) Ditado.i.parar();
    super.dispose();
  }

  Future<void> _alternar() async {
    if (Ditado.i.ativo.value == _token) {
      await Ditado.i.parar();
      return;
    }
    _base = widget.controller.text.trimRight();
    final erro = await Ditado.i.iniciar(_token, (palavras, fim) {
      if (palavras.isEmpty) return;
      var p = palavras.trim();
      if (_base.isEmpty || _base.endsWith('.')) {
        p = p[0].toUpperCase() + p.substring(1);
      }
      final novo = _base.isEmpty ? p : '$_base $p';
      widget.controller.value = TextEditingValue(
        text: novo,
        selection: TextSelection.collapsed(offset: novo.length),
      );
      widget.onChanged?.call();
    });
    if (erro != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(erro)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Object?>(
      valueListenable: Ditado.i.ativo,
      builder: (context, ativo, _) {
        final ouvindo = ativo == _token;
        final cs = Theme.of(context).colorScheme;
        if (widget.grande) {
          return FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: ouvindo ? Colors.red : cs.primary,
              minimumSize: const Size.fromHeight(56),
            ),
            onPressed: _alternar,
            icon: Icon(ouvindo ? Icons.stop : Icons.mic, size: 28),
            label: Text(ouvindo ? 'Ouvindo… toque para parar' : 'Ditar descrição',
                style: const TextStyle(fontSize: 16)),
          );
        }
        return IconButton.filledTonal(
          tooltip: ouvindo ? 'Parar' : 'Ditar',
          style: ouvindo ? IconButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white) : null,
          onPressed: _alternar,
          icon: Icon(ouvindo ? Icons.stop : Icons.mic),
        );
      },
    );
  }
}
