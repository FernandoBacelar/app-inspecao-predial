import 'package:flutter/material.dart';

import '../sync/gdrive.dart';
import '../sync/sincronia.dart';
import '../tema.dart';
import '../widgets/comum.dart';

String _quando(DateTime? d) {
  if (d == null) return 'nunca';
  final dif = DateTime.now().difference(d);
  if (dif.inSeconds < 60) return 'agora há pouco';
  if (dif.inMinutes < 60) return 'há ${dif.inMinutes} min';
  final h = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  if (dif.inHours < 24 && d.day == DateTime.now().day) return 'hoje às $h';
  return '${dataCurta(d)} às $h';
}

(IconData, Color, String) _info(EstadoSync e) => switch (e) {
      EstadoSync.semCadastro => (Icons.cloud_off_rounded, Cores.cinza, 'Sincronia não configurada'),
      EstadoSync.desconectado => (Icons.cloud_off_rounded, Cores.cinza, 'Google Drive não conectado'),
      EstadoSync.sincronizando => (Icons.cloud_sync_rounded, Cores.ambar, 'Sincronizando…'),
      EstadoSync.ok => (Icons.cloud_done_rounded, Cores.verde, 'Sincronizado'),
      EstadoSync.erro => (Icons.cloud_rounded, Cores.vermelho, 'Falha na sincronia'),
    };

/// Ícone de nuvem na barra superior; toque abre a tela de sincronia.
class BotaoSincronia extends StatelessWidget {
  const BotaoSincronia({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<EstadoSync>(
        valueListenable: Sincronia.i.estado,
        builder: (context, e, _) {
          final (icone, cor, texto) = _info(e);
          return IconButton(
            tooltip: texto,
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SincroniaScreen())),
            icon: Stack(clipBehavior: Clip.none, children: [
              Icon(icone, color: Colors.white),
              if (e != EstadoSync.ok)
                Positioned(
                  right: -2,
                  top: -2,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: cor == Cores.cinza ? Colors.white54 : cor,
                      shape: BoxShape.circle,
                      border: Border.all(color: Cores.marinho, width: 1.5),
                    ),
                  ),
                ),
            ]),
          );
        },
      );
}

class SincroniaScreen extends StatefulWidget {
  const SincroniaScreen({super.key});

  @override
  State<SincroniaScreen> createState() => _SincroniaScreenState();
}

class _SincroniaScreenState extends State<SincroniaScreen> {
  bool _ocupado = false;

  Future<void> _acao(Future<void> Function() f) async {
    setState(() => _ocupado = true);
    try {
      await f();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'.replaceFirst('Exception: ', ''))));
      }
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Sincronia.i;
    return ValueListenableBuilder<EstadoSync>(
      valueListenable: s.estado,
      builder: (context, e, _) {
        final (icone, cor, texto) = _info(e);
        final conectado = GoogleDrive.i.conectado;
        return PaginaPainel(
          tituloBarra: 'Sincronia',
          painel: Painel(
            sobretitulo: 'Google Drive',
            titulo: texto,
            subtitulo: conectado
                ? '${GoogleDrive.i.conta ?? 'Conta Google'} · última: ${_quando(s.ultima)}'
                : 'Celular e notebook com os mesmos dados',
          ),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Row(children: [
                        CaixaIcone(icone, cor, tamanho: 56),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(texto, style: Theme.of(context).textTheme.titleMedium),
                            const SizedBox(height: 4),
                            ValueListenableBuilder<String?>(
                              valueListenable: s.progresso,
                              builder: (_, prog, __) => Text(
                                prog ??
                                    switch (e) {
                                      EstadoSync.semCadastro =>
                                        'Falta cadastrar o app no Google. O Claude Code vai te guiar nisso.',
                                      EstadoSync.desconectado =>
                                        'Conecte sua conta Google para sincronizar com o notebook/celular.',
                                      EstadoSync.erro => s.erro ?? 'Erro desconhecido',
                                      _ => 'Última sincronia: ${_quando(s.ultima)}',
                                    },
                                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                              ),
                            ),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (e == EstadoSync.sincronizando || _ocupado) const LinearProgressIndicator(),
                  const SizedBox(height: 16),
                  if (GoogleDrive.configurado && !conectado)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                      onPressed: _ocupado ? null : () => _acao(s.conectar),
                      icon: const Icon(Icons.login_rounded),
                      label: const Text('Conectar ao Google Drive'),
                    ),
                  if (conectado) ...[
                    FilledButton.icon(
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                      onPressed: (_ocupado || e == EstadoSync.sincronizando) ? null : () => _acao(s.sincronizar),
                      icon: const Icon(Icons.sync_rounded),
                      label: const Text('Sincronizar agora'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                      onPressed: _ocupado
                          ? null
                          : () async {
                              if (await confirmar(context, 'Desconectar o Google Drive?',
                                  'Os dados continuam neste aparelho e no Google Drive, mas deixam de sincronizar.',
                                  ok: 'Desconectar')) {
                                await _acao(s.desconectar);
                              }
                            },
                      icon: const Icon(Icons.logout_rounded),
                      label: const Text('Desconectar'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                      onPressed: (_ocupado || e == EstadoSync.sincronizando)
                          ? null
                          : () async {
                              if (!await confirmar(
                                  context,
                                  'Importar cópia da v1?',
                                  'Copia as obras, patologias e fotos da v1 (pasta "Inspeção Predial" do seu Drive) '
                                      'para esta v2, para testar a IA com obras reais. A v1 não é alterada. '
                                      'Pode repetir depois: nada é duplicado.',
                                  ok: 'Importar')) {
                                return;
                              }
                              String? msg;
                              await _acao(() async => msg = await s.importarV1());
                              if (msg != null && context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg!)));
                              }
                            },
                      icon: const Icon(Icons.download_rounded),
                      label: const Text('Importar cópia da v1'),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Text('COMO FUNCIONA',
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(letterSpacing: 1.2)),
                  const SizedBox(height: 8),
                  const _Dica(Icons.bolt_rounded, 'Automática',
                      'Sincroniza sozinho ~20 segundos depois de cada alteração, ao abrir o app e a cada 5 minutos.'),
                  const _Dica(Icons.folder_rounded, 'Onde fica',
                      'No seu Google Drive, pasta Meu Drive › Inspeção Predial IA (dados e fotos). Serve também de backup.'),
                  const _Dica(Icons.devices_rounded, 'Celular e notebook',
                      'Conecte a mesma conta Google nos dois. Se o mesmo item for alterado nos dois, vale a alteração mais recente.'),
                  const _Dica(Icons.wifi_off_rounded, 'Sem internet',
                      'O app continua funcionando normalmente; sincroniza quando a conexão voltar.'),
                ]),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Dica extends StatelessWidget {
  final IconData icone;
  final String titulo, texto;
  const _Dica(this.icone, this.titulo, this.texto);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CaixaIcone(icone, Theme.of(context).colorScheme.primary, tamanho: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(texto, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ]),
          ),
        ]),
      );
}
