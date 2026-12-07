import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../db.dart';

/// Acesso ao Google Drive, só aos arquivos criados pelo próprio app
/// (pasta "Inspeção Predial IA" no Meu Drive, com dados.json e a subpasta fotos).
class GoogleDrive {
  GoogleDrive._();
  static final GoogleDrive i = GoogleDrive._();

  /// Credenciais do app cadastrado no Google Cloud (passadas na compilação, no GitHub Actions).
  static const clientId = String.fromEnvironment('GOOGLE_CLIENT_ID');
  static const _segredo = String.fromEnvironment('GOOGLE_CLIENT_SECRET');
  static bool get configurado => clientId.isNotEmpty && _segredo.isNotEmpty;

  static const _escopos = 'openid email https://www.googleapis.com/auth/drive.file';
  static const _api = 'https://www.googleapis.com/drive/v3';
  static const _upload = 'https://www.googleapis.com/upload/drive/v3';
  static const _pastaApp = 'Inspeção Predial IA';
  static const _tipoPasta = 'application/vnd.google-apps.folder';

  /// No Android, o navegador volta para o app por este endereço.
  static const _esquemaAndroid = 'br.eng.fernandobacelar.inspecaopredialia';

  String? _refresh;
  String? _acesso;
  DateTime _expira = DateTime(2000);
  String? conta;

  // Identificadores no Drive (descobertos a cada sessão)
  String? _idPasta, _idFotos, _idDados;
  final Map<String, String> _fotos = {};

  bool get conectado => _refresh != null;

  File get _arquivo => File(p.join(Db.i.base.path, 'google.json'));

  Future<void> carregar() async {
    try {
      if (await _arquivo.exists()) {
        final j = jsonDecode(await _arquivo.readAsString()) as Map<String, dynamic>;
        _refresh = j['refresh'] as String?;
        conta = j['conta'] as String?;
      }
    } catch (_) {}
  }

  Future<void> _salvar() async {
    await _arquivo.writeAsString(jsonEncode({'refresh': _refresh, 'conta': conta}));
  }

  // ------------------------------------------------------------------ login

  static String _b64(List<int> b) => base64Url.encode(b).replaceAll('=', '');

  static const _paginaOk = '<!doctype html><html><head><meta charset="utf-8">'
      '<meta name="viewport" content="width=device-width,initial-scale=1">'
      '<title>Inspeção IA</title></head>'
      '<body style="font-family:Segoe UI,Arial,sans-serif;background:#12355B;color:#fff;'
      'display:flex;align-items:center;justify-content:center;height:100vh;margin:0">'
      '<div style="text-align:center"><div style="font-size:56px">&#9989;</div>'
      '<h2>Google Drive conectado</h2><p>Pode fechar esta aba e voltar para o app Inspeção IA.</p>'
      '</div></body></html>';

  /// Abre o login do Google no navegador e guarda a autorização.
  /// O Google devolve o código para um pequeno servidor local do próprio app (127.0.0.1).
  Future<void> conectar() async {
    if (!configurado) throw Exception('App ainda não cadastrado no Google (GOOGLE_CLIENT_ID).');
    final r = Random.secure();
    final verificador = _b64(List<int>.generate(48, (_) => r.nextInt(256)));
    final desafio = _b64(sha256.convert(ascii.encode(verificador)).bytes);
    final estado = _b64(List<int>.generate(12, (_) => r.nextInt(256)));

    final servidor = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirect = 'http://127.0.0.1:${servidor.port}';
    final resposta = Completer<Map<String, String>>();

    servidor.listen((req) async {
      final q = req.uri.queryParameters;
      if (!q.containsKey('code') && !q.containsKey('error')) {
        req.response.statusCode = 404;
        await req.response.close();
        return;
      }
      if (!resposta.isCompleted) resposta.complete(q);
      if (Platform.isAndroid) {
        // Fecha a aba do navegador e volta para o app
        req.response.statusCode = 302;
        req.response.headers.set('Location', '$_esquemaAndroid://auth');
      } else {
        req.response.headers.contentType = ContentType.html;
        req.response.add(utf8.encode(_paginaOk));
      }
      await req.response.close();
    });

    final url = Uri.parse('https://accounts.google.com/o/oauth2/v2/auth').replace(queryParameters: {
      'client_id': clientId,
      'response_type': 'code',
      'redirect_uri': redirect,
      'scope': _escopos,
      'code_challenge': desafio,
      'code_challenge_method': 'S256',
      'state': estado,
      'access_type': 'offline',
      'prompt': 'consent select_account',
    }).toString();

    try {
      if (Platform.isAndroid) {
        FlutterWebAuth2.authenticate(url: url, callbackUrlScheme: _esquemaAndroid).then((_) {}, onError: (_) {
          // Aba fechada sem terminar o login
          Future.delayed(const Duration(seconds: 2), () {
            if (!resposta.isCompleted) resposta.completeError(Exception('Login cancelado.'));
          });
        });
      } else {
        if (!await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
          throw Exception('Não foi possível abrir o navegador.');
        }
      }

      final q = await resposta.future.timeout(const Duration(minutes: 5),
          onTimeout: () => throw Exception('O login demorou demais. Tente de novo.'));
      if (q['error'] != null) {
        throw Exception(q['error'] == 'access_denied' ? 'Acesso não autorizado.' : q['error']);
      }
      if (q['state'] != estado) throw Exception('Resposta de login inválida.');

      await _token({
        'grant_type': 'authorization_code',
        'code': q['code']!,
        'redirect_uri': redirect,
        'code_verifier': verificador,
      });
    } finally {
      await servidor.close(force: true);
    }

    // E-mail da conta, para mostrar na tela
    try {
      final me = await http.get(Uri.parse('https://openidconnect.googleapis.com/v1/userinfo'),
          headers: {'Authorization': 'Bearer $_acesso'});
      conta = (jsonDecode(me.body) as Map<String, dynamic>)['email'] as String?;
    } catch (_) {}
    await _salvar();
  }

  /// Na v2 o token NÃO é revogado no Google: o login do Google é o mesmo
  /// da v1, e revogar aqui desconectaria também o app v1.
  Future<void> desconectar() async {
    _refresh = null;
    _acesso = null;
    conta = null;
    _idPasta = _idFotos = _idDados = null;
    _fotos.clear();
    try {
      await _arquivo.delete();
    } catch (_) {}
  }

  Future<void> _token(Map<String, String> corpo) async {
    final resp = await http.post(Uri.parse('https://oauth2.googleapis.com/token'), body: {
      'client_id': clientId,
      'client_secret': _segredo,
      ...corpo,
    });
    final j = jsonDecode(resp.body) as Map<String, dynamic>;
    if (resp.statusCode != 200) {
      if (j['error'] == 'invalid_grant') {
        await desconectar(); // autorização expirou ou foi revogada
        throw Exception('A conexão com o Google Drive expirou. Conecte de novo.');
      }
      throw Exception(j['error_description'] ?? 'Erro no login (${resp.statusCode})');
    }
    _acesso = j['access_token'] as String;
    _refresh = (j['refresh_token'] as String?) ?? _refresh;
    _expira = DateTime.now().add(Duration(seconds: (j['expires_in'] as num).toInt() - 120));
    await _salvar();
  }

  Future<Map<String, String>> _cab([Map<String, String> extra = const {}]) async {
    if (_refresh == null) throw Exception('Google Drive não conectado.');
    if (_acesso == null || DateTime.now().isAfter(_expira)) {
      await _token({'grant_type': 'refresh_token', 'refresh_token': _refresh!});
    }
    return {'Authorization': 'Bearer $_acesso', ...extra};
  }

  void _verificar(http.Response r, String acao) {
    if (r.statusCode >= 200 && r.statusCode < 300) return;
    throw HttpException('$acao: erro ${r.statusCode} ${r.body.length > 200 ? r.body.substring(0, 200) : r.body}');
  }

  // ------------------------------------------------------------------ arquivos

  static String _aspas(String s) => s.replaceAll(r'\', r'\\').replaceAll("'", r"\'");

  /// Procura arquivos pelo filtro do Drive (só os criados por este app são visíveis).
  Future<List<Map<String, dynamic>>> _buscar(String filtro, {String campos = 'id,name'}) async {
    final lista = <Map<String, dynamic>>[];
    String? pagina;
    do {
      final r = await http.get(
          Uri.parse('$_api/files').replace(queryParameters: {
            'q': '$filtro and trashed=false',
            'fields': 'nextPageToken,files($campos)',
            'pageSize': '1000',
            'orderBy': 'createdTime',
            'spaces': 'drive',
            if (pagina != null) 'pageToken': pagina,
          }),
          headers: await _cab());
      _verificar(r, 'Consultar o Drive');
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      lista.addAll((j['files'] as List).cast<Map<String, dynamic>>());
      pagina = j['nextPageToken'] as String?;
    } while (pagina != null);
    return lista;
  }

  Future<String> _pasta(String nome, String? pai) async {
    final achadas = await _buscar("name='${_aspas(nome)}' and mimeType='$_tipoPasta'"
        "${pai == null ? '' : " and '$pai' in parents"}");
    if (achadas.isNotEmpty) return achadas.first['id'] as String;
    final r = await http.post(Uri.parse('$_api/files?fields=id'),
        headers: await _cab({'Content-Type': 'application/json; charset=UTF-8'}),
        body: jsonEncode({
          'name': nome,
          'mimeType': _tipoPasta,
          if (pai != null) 'parents': [pai],
        }));
    _verificar(r, 'Criar pasta $nome');
    return (jsonDecode(r.body) as Map<String, dynamic>)['id'] as String;
  }

  Future<String> _raiz() async => _idPasta ??= await _pasta(_pastaApp, null);
  Future<String> _pastaFotos() async => _idFotos ??= await _pasta('fotos', await _raiz());

  /// Cria um arquivo novo (envio em duas etapas, aceita arquivos grandes).
  Future<Map<String, dynamic>> _criar(String nome, String pai, List<int> bytes, String tipo) async {
    final ini = await http.post(Uri.parse('$_upload/files?uploadType=resumable&fields=id,version'),
        headers: await _cab({'Content-Type': 'application/json; charset=UTF-8', 'X-Upload-Content-Type': tipo}),
        body: jsonEncode({
          'name': nome,
          'parents': [pai],
        }));
    _verificar(ini, 'Preparar envio de $nome');
    final destino = ini.headers['location'];
    if (destino == null) throw Exception('Envio de $nome recusado pelo Drive.');
    final r = await http.put(Uri.parse(destino), headers: await _cab({'Content-Type': tipo}), body: bytes);
    _verificar(r, 'Enviar $nome');
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  Future<Uint8List?> _conteudo(String id) async {
    final r = await http.get(Uri.parse('$_api/files/$id?alt=media'), headers: await _cab());
    if (r.statusCode == 404) return null;
    _verificar(r, 'Baixar arquivo');
    return r.bodyBytes;
  }

  // ------------------------------------------------------------------ dados

  /// Baixa o arquivo de dados. Retorna (conteúdo, versão) ou (null, null) se ainda não existe.
  Future<(String?, String?)> baixarDados() async {
    final achados = await _buscar("name='dados.json' and '${await _raiz()}' in parents", campos: 'id,version');
    if (achados.isEmpty) {
      _idDados = null;
      return (null, null);
    }
    _idDados = achados.first['id'] as String;
    final bytes = await _conteudo(_idDados!);
    if (bytes == null) return (null, null);
    return (utf8.decode(bytes), '${achados.first['version']}');
  }

  /// Envia o arquivo de dados. Retorna false se outro aparelho gravou depois da leitura.
  Future<bool> enviarDados(String json, String? versao) async {
    final bytes = utf8.encode(json);
    if (_idDados == null) {
      final r = await _criar('dados.json', await _raiz(), bytes, 'application/json');
      _idDados = r['id'] as String?;
      return true;
    }
    final atual = await http.get(Uri.parse('$_api/files/$_idDados?fields=version'), headers: await _cab());
    _verificar(atual, 'Conferir dados');
    if ('${(jsonDecode(atual.body) as Map<String, dynamic>)['version']}' != versao) return false;
    final r = await http.patch(Uri.parse('$_upload/files/$_idDados?uploadType=media'),
        headers: await _cab({'Content-Type': 'application/json'}), body: bytes);
    _verificar(r, 'Enviar dados');
    return true;
  }

  // ------------------------------------------------------------------ fotos

  Future<Set<String>> listarFotos() async {
    _fotos.clear();
    for (final f in await _buscar("'${await _pastaFotos()}' in parents")) {
      _fotos.putIfAbsent(f['name'] as String, () => f['id'] as String);
    }
    return _fotos.keys.toSet();
  }

  Future<void> enviarFoto(String nome, Uint8List bytes) async {
    final r = await _criar(nome, await _pastaFotos(), bytes, 'image/jpeg');
    final id = r['id'] as String?;
    if (id != null) _fotos[nome] = id;
  }

  Future<Uint8List?> baixarFoto(String nome) async {
    final id = _fotos[nome];
    return id == null ? null : _conteudo(id);
  }

  Future<void> excluirFoto(String nome) async {
    final id = _fotos.remove(nome);
    if (id == null) return;
    final r = await http.delete(Uri.parse('$_api/files/$id'), headers: await _cab());
    if (r.statusCode == 404) return;
    _verificar(r, 'Excluir foto');
  }

  // ------------------------------------------------------------------ cópia da v1

  /// Pasta da v1 no Drive. A v2 só LÊ dela (o login do Google é o mesmo app
  /// cadastrado, então a v2 enxerga os arquivos criados pela v1).
  static const _pastaV1 = 'Inspeção Predial';

  Future<String?> _pastaExistente(String nome, String pai) async {
    final achadas = await _buscar("name='${_aspas(nome)}' and mimeType='$_tipoPasta' and '$pai' in parents");
    return achadas.isEmpty ? null : achadas.first['id'] as String;
  }

  /// Lê os dados e a lista de fotos da v1: (conteúdo do dados.json, nome da foto -> id).
  Future<(String, Map<String, String>)> lerCopiaV1() async {
    final raiz = await _pastaExistente(_pastaV1, 'root');
    if (raiz == null) {
      throw Exception('Não achei a pasta "Inspeção Predial" da v1 no Meu Drive. Abra a v1, conecte a '
          'mesma conta Google e sincronize antes de importar.');
    }
    final dados = await _buscar("name='dados.json' and '$raiz' in parents");
    if (dados.isEmpty) throw Exception('A pasta da v1 ainda não tem dados. Sincronize a v1 primeiro.');
    final bytes = await _conteudo(dados.first['id'] as String);
    if (bytes == null) throw Exception('Não foi possível ler os dados da v1.');
    final fotos = <String, String>{};
    final pf = await _pastaExistente('fotos', raiz);
    if (pf != null) {
      for (final f in await _buscar("'$pf' in parents")) {
        fotos.putIfAbsent(f['name'] as String, () => f['id'] as String);
      }
    }
    return (utf8.decode(bytes), fotos);
  }

  Future<Uint8List?> baixarArquivo(String id) => _conteudo(id);
}
