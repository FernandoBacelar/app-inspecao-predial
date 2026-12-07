import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../db.dart';

/// Acesso ao OneDrive pessoal (Microsoft Graph), só na pasta do app:
/// OneDrive › Aplicativos › Inspeção Predial.
class OneDrive {
  OneDrive._();
  static final OneDrive i = OneDrive._();

  /// ID do app cadastrado na Microsoft (passado na compilação, no GitHub Actions).
  static const clientId = String.fromEnvironment('MS_CLIENT_ID');
  static bool get configurado => clientId.isNotEmpty;

  static const _autoridade = 'https://login.microsoftonline.com/consumers/oauth2/v2.0';
  static const _escopos = 'Files.ReadWrite.AppFolder offline_access User.Read';
  static const _graph = 'https://graph.microsoft.com/v1.0/me/drive/special/approot';

  static const _esquemaAndroid = 'br.eng.fernandobacelar.inspecaopredial';
  static const _portaWindows = 43823;

  static String get _redirect =>
      Platform.isWindows ? 'http://localhost:$_portaWindows' : '$_esquemaAndroid://auth';
  static String get _esquemaRetorno =>
      Platform.isWindows ? 'http://localhost:$_portaWindows' : _esquemaAndroid;

  String? _refresh;
  String? _acesso;
  DateTime _expira = DateTime(2000);
  String? conta;

  bool get conectado => _refresh != null;

  File get _arquivo => File(p.join(Db.i.base.path, 'onedrive.json'));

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

  /// Abre o login da Microsoft e guarda a autorização.
  Future<void> conectar() async {
    if (!configurado) throw Exception('App ainda não cadastrado na Microsoft (MS_CLIENT_ID).');
    final r = Random.secure();
    final verificador = _b64(List<int>.generate(48, (_) => r.nextInt(256)));
    final desafio = _b64(sha256.convert(ascii.encode(verificador)).bytes);
    final estado = _b64(List<int>.generate(12, (_) => r.nextInt(256)));

    final url = Uri.parse('$_autoridade/authorize').replace(queryParameters: {
      'client_id': clientId,
      'response_type': 'code',
      'redirect_uri': _redirect,
      'response_mode': 'query',
      'scope': _escopos,
      'code_challenge': desafio,
      'code_challenge_method': 'S256',
      'state': estado,
      'prompt': 'select_account',
    });

    final retorno = await FlutterWebAuth2.authenticate(url: url.toString(), callbackUrlScheme: _esquemaRetorno);
    final q = Uri.parse(retorno).queryParameters;
    if (q['error'] != null) throw Exception(q['error_description'] ?? q['error']);
    if (q['state'] != estado) throw Exception('Resposta de login inválida.');
    final code = q['code'];
    if (code == null) throw Exception('Login cancelado.');

    await _token({
      'grant_type': 'authorization_code',
      'code': code,
      'redirect_uri': _redirect,
      'code_verifier': verificador,
    });

    // Nome da conta, para mostrar na tela
    try {
      final me = await http.get(Uri.parse('https://graph.microsoft.com/v1.0/me'),
          headers: {'Authorization': 'Bearer $_acesso'});
      final j = jsonDecode(me.body) as Map<String, dynamic>;
      conta = (j['userPrincipalName'] ?? j['mail'] ?? j['displayName']) as String?;
    } catch (_) {}
    await _salvar();
  }

  Future<void> desconectar() async {
    _refresh = null;
    _acesso = null;
    conta = null;
    try {
      await _arquivo.delete();
    } catch (_) {}
  }

  Future<void> _token(Map<String, String> corpo) async {
    final resp = await http.post(Uri.parse('$_autoridade/token'), body: {
      'client_id': clientId,
      'scope': _escopos,
      ...corpo,
    });
    final j = jsonDecode(resp.body) as Map<String, dynamic>;
    if (resp.statusCode != 200) {
      if (j['error'] == 'invalid_grant') {
        await desconectar(); // autorização expirou ou foi revogada
        throw Exception('A conexão com o OneDrive expirou. Conecte de novo.');
      }
      throw Exception(j['error_description'] ?? 'Erro no login (${resp.statusCode})');
    }
    _acesso = j['access_token'] as String;
    _refresh = (j['refresh_token'] as String?) ?? _refresh;
    _expira = DateTime.now().add(Duration(seconds: (j['expires_in'] as num).toInt() - 120));
    await _salvar();
  }

  Future<Map<String, String>> _cab([Map<String, String> extra = const {}]) async {
    if (_refresh == null) throw Exception('OneDrive não conectado.');
    if (_acesso == null || DateTime.now().isAfter(_expira)) {
      await _token({'grant_type': 'refresh_token', 'refresh_token': _refresh!});
    }
    return {'Authorization': 'Bearer $_acesso', ...extra};
  }

  void _verificar(http.Response r, String acao) {
    if (r.statusCode >= 200 && r.statusCode < 300) return;
    throw HttpException('$acao: erro ${r.statusCode} ${r.body.length > 200 ? r.body.substring(0, 200) : r.body}');
  }

  // ------------------------------------------------------------------ dados

  /// Baixa um arquivo da pasta do app. Retorna null se não existe.
  /// Usa o link de download temporário da Microsoft (não precisa do login).
  Future<({Uint8List bytes, String? eTag})?> _baixar(String caminho) async {
    final meta = await http.get(Uri.parse('$_graph:/$caminho'), headers: await _cab());
    if (meta.statusCode == 404) return null;
    _verificar(meta, 'Ler $caminho');
    final j = jsonDecode(meta.body) as Map<String, dynamic>;
    final link = j['@microsoft.graph.downloadUrl'] as String;
    final r = await http.get(Uri.parse(link));
    _verificar(r, 'Baixar $caminho');
    return (bytes: r.bodyBytes, eTag: j['eTag'] as String?);
  }

  /// Baixa o arquivo de dados. Retorna (conteúdo, eTag) ou (null, null) se ainda não existe.
  Future<(String?, String?)> baixarDados() async {
    final r = await _baixar('dados.json');
    if (r == null) return (null, null);
    return (utf8.decode(r.bytes), r.eTag);
  }

  /// Envia o arquivo de dados. Retorna false se outro aparelho gravou antes (conflito).
  Future<bool> enviarDados(String json, String? eTag) async {
    final uri = Uri.parse(eTag == null
        ? '$_graph:/dados.json:/content?@microsoft.graph.conflictBehavior=fail'
        : '$_graph:/dados.json:/content');
    final r = await http.put(uri,
        headers: await _cab({
          'Content-Type': 'application/json',
          if (eTag != null) 'If-Match': eTag,
        }),
        body: utf8.encode(json));
    if (r.statusCode == 412 || r.statusCode == 409) return false;
    _verificar(r, 'Enviar dados');
    return true;
  }

  // ------------------------------------------------------------------ fotos

  Future<Set<String>> listarFotos() async {
    final nomes = <String>{};
    String? url = '$_graph:/fotos:/children?\$select=name&\$top=999';
    while (url != null) {
      final r = await http.get(Uri.parse(url), headers: await _cab());
      if (r.statusCode == 404) return nomes;
      _verificar(r, 'Listar fotos');
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      for (final v in (j['value'] as List)) {
        nomes.add((v as Map<String, dynamic>)['name'] as String);
      }
      url = j['@odata.nextLink'] as String?;
    }
    return nomes;
  }

  Future<void> enviarFoto(String nome, Uint8List bytes) async {
    final r = await http.put(Uri.parse('$_graph:/fotos/$nome:/content'),
        headers: await _cab({'Content-Type': 'image/jpeg'}), body: bytes);
    _verificar(r, 'Enviar foto');
  }

  Future<Uint8List?> baixarFoto(String nome) async => (await _baixar('fotos/$nome'))?.bytes;

  Future<void> excluirFoto(String nome) async {
    final r = await http.delete(Uri.parse('$_graph:/fotos/$nome'), headers: await _cab());
    if (r.statusCode == 404) return;
    _verificar(r, 'Excluir foto');
  }
}
