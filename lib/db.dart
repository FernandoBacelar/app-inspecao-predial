import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show sqfliteFfiInit, databaseFactoryFfi;

import 'exif.dart';

// ---------------------------------------------------------------------------
// Modelos
// ---------------------------------------------------------------------------

class Obra {
  final int id;
  final String nome;
  final DateTime criadoEm;
  Obra({required this.id, required this.nome, required this.criadoEm});

  factory Obra.fromMap(Map<String, Object?> m) => Obra(
        id: m['id'] as int,
        nome: m['nome'] as String,
        criadoEm: DateTime.fromMillisecondsSinceEpoch(m['criado_em'] as int),
      );
}

class Area {
  final int id;
  final int obraId;
  final String nome;
  final DateTime data;
  /// Parecer/conclusão da área para o relatório (v2; pode ser escrito com a IA).
  final String parecer;
  Area({required this.id, required this.obraId, required this.nome, required this.data, this.parecer = ''});

  factory Area.fromMap(Map<String, Object?> m) => Area(
        id: m['id'] as int,
        obraId: m['obra_id'] as int,
        nome: m['nome'] as String,
        data: DateTime.fromMillisecondsSinceEpoch(m['data'] as int),
        parecer: (m['parecer'] as String?) ?? '',
      );
}

enum StatusAmbiente { naoInspecionado, semPatologia, comPatologia, incompleto }

class Ambiente {
  final int id;
  final int areaId;
  final String nome;
  final bool semPatologias;
  // Preenchidos pela consulta de listagem
  final int qtdItens;
  final int qtdIncompletos;

  Ambiente({
    required this.id,
    required this.areaId,
    required this.nome,
    required this.semPatologias,
    this.qtdItens = 0,
    this.qtdIncompletos = 0,
  });

  StatusAmbiente get status {
    if (qtdItens > 0) {
      return qtdIncompletos > 0 ? StatusAmbiente.incompleto : StatusAmbiente.comPatologia;
    }
    return semPatologias ? StatusAmbiente.semPatologia : StatusAmbiente.naoInspecionado;
  }

  factory Ambiente.fromMap(Map<String, Object?> m) => Ambiente(
        id: m['id'] as int,
        areaId: m['area_id'] as int,
        nome: m['nome'] as String,
        semPatologias: (m['sem_patologias'] as int) == 1,
        qtdItens: (m['qtd_itens'] as int?) ?? 0,
        qtdIncompletos: (m['qtd_incompletos'] as int?) ?? 0,
      );
}

class Foto {
  final int id;
  /// Patologia dona da foto; numa foto de reinspeção, o registro da reinspeção.
  final int itemId;
  final int numero;
  final String caminho;
  final DateTime criadoEm;
  /// Marcações desenhadas por cima (JSON, ver marcacao.dart). A foto em si nunca muda.
  String marcacoes;
  /// Foto tirada numa reinspeção (tabela reinsp_fotos).
  final bool reinsp;
  Foto({
    required this.id,
    required this.itemId,
    required this.numero,
    required this.caminho,
    required this.criadoEm,
    this.marcacoes = '',
    this.reinsp = false,
  });

  bool get marcada => marcacoes.trim().isNotEmpty && marcacoes.trim() != '[]';

  /// Rótulo do número: "3" (vistoria) ou "R3" (reinspeção).
  String get rotulo => reinsp ? 'R$numero' : '$numero';

  factory Foto.fromMap(Map<String, Object?> m) => Foto(
        id: m['id'] as int,
        itemId: m['item_id'] as int,
        numero: m['numero'] as int,
        caminho: m['caminho'] as String,
        criadoEm: DateTime.fromMillisecondsSinceEpoch(m['criado_em'] as int),
        marcacoes: (m['marcacoes'] as String?) ?? '',
      );

  factory Foto.reinspFromMap(Map<String, Object?> m) => Foto(
        id: m['id'] as int,
        itemId: m['reinsp_item_id'] as int,
        numero: m['numero'] as int,
        caminho: m['caminho'] as String,
        criadoEm: DateTime.fromMillisecondsSinceEpoch(m['criado_em'] as int),
        marcacoes: (m['marcacoes'] as String?) ?? '',
        reinsp: true,
      );
}

// ---------------------------------------------------------------------------
// Reinspeção
// ---------------------------------------------------------------------------

const situacoesReinsp = ['Corrigida', 'Parcial', 'Pendente', 'Não verificada'];

class Reinspecao {
  final int id;
  final int obraId;
  final String nome;
  final DateTime criadoEm;
  Reinspecao({required this.id, required this.obraId, required this.nome, required this.criadoEm});

  factory Reinspecao.fromMap(Map<String, Object?> m) => Reinspecao(
        id: m['id'] as int,
        obraId: m['obra_id'] as int,
        nome: m['nome'] as String,
        criadoEm: DateTime.fromMillisecondsSinceEpoch(m['criado_em'] as int),
      );
}

/// Uma patologia da vistoria original e o que foi visto nela na reinspeção.
class EntradaReinsp {
  final String area;
  final String ambiente;
  final Item item;
  /// Registro da reinspeção (null enquanto nada foi feito nesta patologia).
  int? reinspItemId;
  String situacao;
  String observacao;
  List<Foto> fotosNovas;
  EntradaReinsp({
    required this.area,
    required this.ambiente,
    required this.item,
    this.reinspItemId,
    this.situacao = '',
    this.observacao = '',
    this.fotosNovas = const [],
  });

  bool get verificada => situacao.isNotEmpty;
}

/// Contagem de uma reinspeção, para a lista.
class ResumoReinsp {
  final int total;
  final Map<String, int> porSituacao;
  final DateTime? inicio, fim;
  const ResumoReinsp(this.total, this.porSituacao, this.inicio, this.fim);
  int get verificadas => porSituacao.values.fold(0, (a, b) => a + b);
  int qtd(String s) => porSituacao[s] ?? 0;
}

const criticidades = ['Mínima', 'Média', 'Crítica'];
const prazosSugeridos = ['Imediato', '1 mês', '3 meses', '6 meses', '12 meses'];

class Item {
  final int id;
  final int ambienteId;
  String descricao;
  bool piso;
  bool parede;
  bool teto;
  String recomendacao;
  String criticidade;
  String prazo;
  /// Observações livres; saem na ficha do relatório quando preenchidas.
  String observacao;
  /// Execução (opcional): saem na lista do relatório e no Excel, não nas fichas.
  DateTime? dataProgramada;
  String responsavel;
  final DateTime criadoEm;
  List<Foto> fotos;

  Item({
    required this.id,
    required this.ambienteId,
    this.descricao = '',
    this.piso = false,
    this.parede = false,
    this.teto = false,
    this.recomendacao = '',
    this.criticidade = '',
    this.prazo = '',
    this.observacao = '',
    this.dataProgramada,
    this.responsavel = '',
    required this.criadoEm,
    this.fotos = const [],
  });

  bool get incompleto =>
      recomendacao.trim().isEmpty || criticidade.isEmpty || prazo.trim().isEmpty;

  bool get vazio =>
      descricao.trim().isEmpty && fotos.isEmpty && recomendacao.trim().isEmpty && observacao.trim().isEmpty &&
      dataProgramada == null && responsavel.trim().isEmpty;

  /// Campos que faltam, para mostrar ao usuário.
  List<String> get faltando => [
        if (recomendacao.trim().isEmpty) 'recomendação',
        if (criticidade.isEmpty) 'criticidade',
        if (prazo.trim().isEmpty) 'prazo',
      ];

  factory Item.fromMap(Map<String, Object?> m) => Item(
        id: m['id'] as int,
        ambienteId: m['ambiente_id'] as int,
        descricao: m['descricao'] as String,
        piso: (m['piso'] as int) == 1,
        parede: (m['parede'] as int) == 1,
        teto: (m['teto'] as int) == 1,
        recomendacao: m['recomendacao'] as String,
        criticidade: m['criticidade'] as String,
        prazo: m['prazo'] as String,
        observacao: (m['observacao'] as String?) ?? '',
        dataProgramada: m['data_programada'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(m['data_programada'] as int),
        responsavel: (m['responsavel'] as String?) ?? '',
        criadoEm: DateTime.fromMillisecondsSinceEpoch(m['criado_em'] as int),
      );
}

/// Números de uma obra ou área, para os painéis.
class Resumo {
  final int areas, ambientes, inspecionados, itens, incompletos, criticas, fotos;
  /// Data da primeira e da última foto (período da vistoria).
  final DateTime? inicio, fim;
  const Resumo({
    this.inicio,
    this.fim,
    this.areas = 0,
    this.ambientes = 0,
    this.inspecionados = 0,
    this.itens = 0,
    this.incompletos = 0,
    this.criticas = 0,
    this.fotos = 0,
  });

  double get progresso => ambientes == 0 ? 0 : inspecionados / ambientes;

  factory Resumo.fromMap(Map<String, Object?> m) => Resumo(
        areas: (m['areas'] as int?) ?? 0,
        ambientes: (m['ambientes'] as int?) ?? 0,
        inspecionados: (m['inspecionados'] as int?) ?? 0,
        itens: (m['itens'] as int?) ?? 0,
        incompletos: (m['incompletos'] as int?) ?? 0,
        criticas: (m['criticas'] as int?) ?? 0,
        fotos: (m['fotos'] as int?) ?? 0,
        inicio: m['inicio'] == null ? null : DateTime.fromMillisecondsSinceEpoch(m['inicio'] as int),
        fim: m['fim'] == null ? null : DateTime.fromMillisecondsSinceEpoch(m['fim'] as int),
      );

  Resumo operator +(Resumo o) => Resumo(
        areas: areas + o.areas,
        ambientes: ambientes + o.ambientes,
        inspecionados: inspecionados + o.inspecionados,
        itens: itens + o.itens,
        incompletos: incompletos + o.incompletos,
        criticas: criticas + o.criticas,
        fotos: fotos + o.fotos,
        inicio: _menor(inicio, o.inicio),
        fim: _maior(fim, o.fim),
      );

  static DateTime? _menor(DateTime? a, DateTime? b) => a == null ? b : (b == null || a.isBefore(b) ? a : b);
  static DateTime? _maior(DateTime? a, DateTime? b) => a == null ? b : (b == null || a.isAfter(b) ? a : b);
}

// ---------------------------------------------------------------------------
// Banco local (SQLite) + pasta de fotos
//
// Versão 2: cada registro tem um "uuid" (identidade comum entre celular e
// notebook), "atualizado_em" (para saber qual alteração é a mais recente) e
// "excluido" (exclusão marcada, para que ela também chegue ao outro aparelho).
// ---------------------------------------------------------------------------

String novoUuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

const _tabelas = ['obras', 'areas', 'ambientes', 'itens', 'fotos'];

class Db {
  Db._();
  static final Db i = Db._();

  late Database _db;
  late Directory _base;

  Directory get base => _base;

  /// Aumenta a cada alteração feita neste aparelho (dispara a sincronia).
  final ValueNotifier<int> mudancasLocais = ValueNotifier(0);

  /// Aumenta quando a sincronia traz alterações do outro aparelho (telas recarregam).
  final ValueNotifier<int> mudancasRemotas = ValueNotifier(0);

  void _mudou() => mudancasLocais.value++;

  Future<void> abrir() async {
    if (Platform.isWindows || Platform.isLinux) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final docs = await getApplicationDocumentsDirectory();
      _base = Directory(p.join(docs.path, 'Inspecao Predial IA'));
      await _base.create(recursive: true);
    } else {
      _base = await getApplicationDocumentsDirectory();
    }
    _db = await openDatabase(
      p.join(_base.path, 'inspecao.db'),
      version: 6,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, v) async {
        await _criarV1(db);
        await _migrarV2(db);
        await _migrarV3(db);
        await _migrarV4(db);
        await _migrarV5(db);
        await _migrarV6(db);
      },
      onUpgrade: (db, antiga, nova) async {
        if (antiga < 2) await _migrarV2(db);
        if (antiga < 3) await _migrarV3(db);
        if (antiga < 4) await _migrarV4(db);
        if (antiga < 5) await _migrarV5(db);
        if (antiga < 6) await _migrarV6(db);
      },
    );
  }

  Future<void> _criarV1(Database db) async {
    await db.execute('''
      CREATE TABLE obras(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        nome TEXT NOT NULL,
        criado_em INTEGER NOT NULL)''');
    await db.execute('''
      CREATE TABLE areas(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        obra_id INTEGER NOT NULL REFERENCES obras(id) ON DELETE CASCADE,
        nome TEXT NOT NULL,
        data INTEGER NOT NULL,
        criado_em INTEGER NOT NULL)''');
    await db.execute('''
      CREATE TABLE ambientes(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        area_id INTEGER NOT NULL REFERENCES areas(id) ON DELETE CASCADE,
        nome TEXT NOT NULL,
        sem_patologias INTEGER NOT NULL DEFAULT 0,
        criado_em INTEGER NOT NULL)''');
    await db.execute('''
      CREATE TABLE itens(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        ambiente_id INTEGER NOT NULL REFERENCES ambientes(id) ON DELETE CASCADE,
        descricao TEXT NOT NULL DEFAULT '',
        piso INTEGER NOT NULL DEFAULT 0,
        parede INTEGER NOT NULL DEFAULT 0,
        teto INTEGER NOT NULL DEFAULT 0,
        recomendacao TEXT NOT NULL DEFAULT '',
        criticidade TEXT NOT NULL DEFAULT '',
        prazo TEXT NOT NULL DEFAULT '',
        criado_em INTEGER NOT NULL)''');
    await db.execute('''
      CREATE TABLE fotos(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        item_id INTEGER NOT NULL REFERENCES itens(id) ON DELETE CASCADE,
        obra_id INTEGER NOT NULL,
        numero INTEGER NOT NULL,
        caminho TEXT NOT NULL,
        criado_em INTEGER NOT NULL)''');
  }

  /// Acrescenta uuid / atualizado_em / excluido e preenche os registros existentes.
  Future<void> _migrarV2(Database db) async {
    for (final t in _tabelas) {
      await db.execute('ALTER TABLE $t ADD COLUMN uuid TEXT');
      await db.execute('ALTER TABLE $t ADD COLUMN atualizado_em INTEGER NOT NULL DEFAULT 0');
      await db.execute('ALTER TABLE $t ADD COLUMN excluido INTEGER NOT NULL DEFAULT 0');
      final linhas = await db.query(t, columns: ['id', 'criado_em']);
      for (final l in linhas) {
        await db.update(t, {'uuid': novoUuid(), 'atualizado_em': l['criado_em']},
            where: 'id=?', whereArgs: [l['id']]);
      }
      await db.execute('CREATE UNIQUE INDEX idx_${t}_uuid ON $t(uuid)');
    }
  }

  /// v3 (só na v2 com IA): parecer da área.
  Future<void> _migrarV3(Database db) async {
    await db.execute("ALTER TABLE areas ADD COLUMN parecer TEXT NOT NULL DEFAULT ''");
  }

  /// v4: observações da patologia.
  Future<void> _migrarV4(Database db) async {
    await db.execute("ALTER TABLE itens ADD COLUMN observacao TEXT NOT NULL DEFAULT ''");
  }

  /// v5: execução da patologia (data programada e responsável).
  Future<void> _migrarV5(Database db) async {
    await db.execute('ALTER TABLE itens ADD COLUMN data_programada INTEGER');
    await db.execute("ALTER TABLE itens ADD COLUMN responsavel TEXT NOT NULL DEFAULT ''");
  }

  /// v6: marcações nas fotos e reinspeção.
  Future<void> _migrarV6(Database db) async {
    await db.execute("ALTER TABLE fotos ADD COLUMN marcacoes TEXT NOT NULL DEFAULT ''");
    const comuns = 'criado_em INTEGER NOT NULL, uuid TEXT, '
        'atualizado_em INTEGER NOT NULL DEFAULT 0, excluido INTEGER NOT NULL DEFAULT 0';
    await db.execute('''CREATE TABLE reinspecoes(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        obra_id INTEGER NOT NULL,
        nome TEXT NOT NULL,
        $comuns)''');
    await db.execute('''CREATE TABLE reinsp_itens(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        reinspecao_id INTEGER NOT NULL,
        item_id INTEGER NOT NULL,
        situacao TEXT NOT NULL DEFAULT '',
        observacao TEXT NOT NULL DEFAULT '',
        $comuns)''');
    await db.execute('''CREATE TABLE reinsp_fotos(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        reinsp_item_id INTEGER NOT NULL,
        numero INTEGER NOT NULL,
        caminho TEXT NOT NULL,
        marcacoes TEXT NOT NULL DEFAULT '',
        $comuns)''');
    for (final t in ['reinspecoes', 'reinsp_itens', 'reinsp_fotos']) {
      await db.execute('CREATE UNIQUE INDEX idx_${t}_uuid ON $t(uuid)');
    }
    await db.execute('CREATE INDEX idx_reinsp_itens_r ON reinsp_itens(reinspecao_id, item_id)');
  }

  int get _agora => DateTime.now().millisecondsSinceEpoch;

  /// Campos comuns de um registro novo.
  Map<String, Object?> _novo() {
    final t = _agora;
    return {'uuid': novoUuid(), 'criado_em': t, 'atualizado_em': t, 'excluido': 0};
  }

  // ---- Obras ----
  Future<List<Obra>> obras() async =>
      (await _db.query('obras', where: 'excluido=0', orderBy: 'criado_em DESC')).map(Obra.fromMap).toList();

  Future<Obra> obra(int id) async =>
      Obra.fromMap((await _db.query('obras', where: 'id=?', whereArgs: [id])).first);

  Future<int> criarObra(String nome) async {
    final id = await _db.insert('obras', {..._novo(), 'nome': nome});
    _mudou();
    return id;
  }

  Future<void> renomearObra(int id, String nome) async {
    await _db.update('obras', {'nome': nome, 'atualizado_em': _agora}, where: 'id=?', whereArgs: [id]);
    _mudou();
  }

  Future<void> excluirObra(int id) async {
    await _excluirEmCascata(
      fotos: 'obra_id = ?',
      itens: 'ambiente_id IN (SELECT am.id FROM ambientes am JOIN areas ar ON ar.id = am.area_id WHERE ar.obra_id = ?)',
      ambientes: 'area_id IN (SELECT id FROM areas WHERE obra_id = ?)',
      areas: 'obra_id = ?',
      obras: 'id = ?',
      arg: id,
    );
    await _apagarPasta(pastaObra(id));
  }

  // ---- Áreas ----
  Future<List<Area>> areas(int obraId) async => (await _db.query('areas',
          where: 'obra_id=? AND excluido=0', whereArgs: [obraId], orderBy: 'criado_em ASC'))
      .map(Area.fromMap)
      .toList();

  Future<Area> area(int id) async =>
      Area.fromMap((await _db.query('areas', where: 'id=?', whereArgs: [id])).first);

  Future<int> criarArea(int obraId, String nome) async {
    final n = _novo();
    final id = await _db.insert('areas', {...n, 'obra_id': obraId, 'nome': nome, 'data': n['criado_em']});
    _mudou();
    return id;
  }

  Future<void> atualizarArea(int id, {String? nome, DateTime? data, String? parecer}) async {
    await _db.update(
        'areas',
        {
          if (nome != null) 'nome': nome,
          if (data != null) 'data': data.millisecondsSinceEpoch,
          if (parecer != null) 'parecer': parecer,
          'atualizado_em': _agora,
        },
        where: 'id=?',
        whereArgs: [id]);
    _mudou();
  }

  Future<void> excluirArea(Area a) async {
    await _excluirEmCascata(
      fotos: 'item_id IN (SELECT i.id FROM itens i JOIN ambientes am ON am.id = i.ambiente_id WHERE am.area_id = ?)',
      itens: 'ambiente_id IN (SELECT id FROM ambientes WHERE area_id = ?)',
      ambientes: 'area_id = ?',
      areas: 'id = ?',
      arg: a.id,
    );
  }

  // ---- Ambientes ----
  Future<List<Ambiente>> ambientes(int areaId) async {
    final rows = await _db.rawQuery('''
      SELECT a.*,
        (SELECT COUNT(*) FROM itens i WHERE i.ambiente_id = a.id AND i.excluido = 0) AS qtd_itens,
        (SELECT COUNT(*) FROM itens i WHERE i.ambiente_id = a.id AND i.excluido = 0 AND $_incompleto) AS qtd_incompletos
      FROM ambientes a WHERE a.area_id = ? AND a.excluido = 0 ORDER BY a.criado_em ASC''', [areaId]);
    return rows.map(Ambiente.fromMap).toList();
  }

  Future<Ambiente> ambiente(int id) async =>
      Ambiente.fromMap((await _db.query('ambientes', where: 'id=?', whereArgs: [id])).first);

  Future<int> criarAmbiente(int areaId, String nome) async {
    final id = await _db.insert('ambientes', {..._novo(), 'area_id': areaId, 'nome': nome, 'sem_patologias': 0});
    _mudou();
    return id;
  }

  Future<void> atualizarAmbiente(int id, {String? nome, bool? semPatologias}) async {
    await _db.update(
        'ambientes',
        {
          if (nome != null) 'nome': nome,
          if (semPatologias != null) 'sem_patologias': semPatologias ? 1 : 0,
          'atualizado_em': _agora,
        },
        where: 'id=?',
        whereArgs: [id]);
    _mudou();
  }

  Future<void> excluirAmbiente(int id) async {
    await _excluirEmCascata(
      fotos: 'item_id IN (SELECT id FROM itens WHERE ambiente_id = ?)',
      itens: 'ambiente_id = ?',
      ambientes: 'id = ?',
      arg: id,
    );
  }

  /// Nomes já usados (para sugerir ao criar), mais usados primeiro.
  Future<List<String>> nomesUsados(String tabela) async {
    final rows = await _db.rawQuery(
        'SELECT nome, COUNT(*) c FROM $tabela WHERE excluido = 0 GROUP BY nome ORDER BY c DESC, nome LIMIT 40');
    return rows.map((r) => r['nome'] as String).toList();
  }

  // ---- Itens (patologias) ----
  Future<List<Item>> itens(int ambienteId) async {
    final rows = await _db.query('itens',
        where: 'ambiente_id=? AND excluido=0', whereArgs: [ambienteId], orderBy: 'criado_em ASC');
    final itens = rows.map(Item.fromMap).toList();
    for (final it in itens) {
      it.fotos = await fotos(it.id);
    }
    return itens;
  }

  /// Responsáveis já usados (sugestões no campo).
  Future<List<String>> responsaveisUsados() async => (await _db.rawQuery(
          "SELECT DISTINCT TRIM(responsavel) AS r FROM itens WHERE excluido = 0 AND TRIM(responsavel) <> '' ORDER BY 1"))
      .map((r) => r['r'] as String)
      .toList();

  /// Ids das patologias de um ambiente, na ordem da lista (para Anterior/Próxima).
  Future<List<int>> idsItens(int ambienteId) async => (await _db.query('itens',
          columns: ['id'], where: 'ambiente_id=? AND excluido=0', whereArgs: [ambienteId], orderBy: 'criado_em ASC'))
      .map((r) => r['id'] as int)
      .toList();

  Future<Item> item(int id) async {
    final it = Item.fromMap((await _db.query('itens', where: 'id=?', whereArgs: [id])).first);
    it.fotos = await fotos(id);
    return it;
  }

  Future<int> criarItem(int ambienteId) async {
    final id = await _db.insert('itens', {..._novo(), 'ambiente_id': ambienteId});
    // Se havia patologia, não faz sentido continuar "sem patologias"
    final amb = await ambiente(ambienteId);
    if (amb.semPatologias) await atualizarAmbiente(ambienteId, semPatologias: false);
    // (não chama _mudou: item vazio só é sincronizado quando receber conteúdo)
    return id;
  }

  Future<void> salvarItem(Item it) async {
    await _db.update(
        'itens',
        {
          'descricao': it.descricao,
          'piso': it.piso ? 1 : 0,
          'parede': it.parede ? 1 : 0,
          'teto': it.teto ? 1 : 0,
          'recomendacao': it.recomendacao,
          'criticidade': it.criticidade,
          'prazo': it.prazo,
          'observacao': it.observacao,
          'data_programada': it.dataProgramada?.millisecondsSinceEpoch,
          'responsavel': it.responsavel,
          'atualizado_em': _agora,
        },
        where: 'id=?',
        whereArgs: [it.id]);
    _mudou();
  }

  Future<void> excluirItem(int id) async {
    await _excluirEmCascata(fotos: 'item_id = ?', itens: 'id = ?', arg: id);
  }

  // ---- Fotos ----
  Future<List<Foto>> fotos(int itemId) async => (await _db.query('fotos',
          where: 'item_id=? AND excluido=0', whereArgs: [itemId], orderBy: 'numero ASC'))
      .map(Foto.fromMap)
      .toList();

  Directory pastaObra(int obraId) => Directory(p.join(_base.path, 'fotos', 'obra_$obraId'));

  /// Fotos recebidas de outro aparelho ficam aqui, pelo uuid.
  String caminhoSync(String uuid) => p.join(_base.path, 'fotos', 'sync', '$uuid.jpg');

  Future<int> _proximoNumero(DatabaseExecutor x, int obraId) async =>
      (Sqflite.firstIntValue(await x.rawQuery('SELECT MAX(numero) FROM fotos WHERE obra_id = ?', [obraId])) ?? 0) + 1;

  /// Copia a foto tirada para a pasta do app (obra/área/ambiente) e numera.
  Future<Foto> adicionarFoto(int itemId, File origem) async {
    final r = (await _db.rawQuery('''
      SELECT am.id AS amb, ar.id AS area, ar.obra_id AS obra
      FROM itens i JOIN ambientes am ON am.id = i.ambiente_id
      JOIN areas ar ON ar.id = am.area_id WHERE i.id = ?''', [itemId])).first;
    final obraId = r['obra'] as int;
    final numero = await _proximoNumero(_db, obraId);

    final pasta = Directory(p.join(pastaObra(obraId).path, 'area_${r['area']}', 'amb_${r['amb']}'));
    await pasta.create(recursive: true);
    final destino = p.join(pasta.path, 'FOTO_${numero.toString().padLeft(4, '0')}.jpg');
    await origem.copy(destino);
    final batida = await dataDaFoto(destino) ?? DateTime.now();
    if (!Platform.isWindows) {
      try {
        await origem.delete(); // cópia temporária da câmera
      } catch (_) {}
    }

    final n = _novo();
    final id = await _db.insert('fotos', {
      ...n,
      'item_id': itemId,
      'obra_id': obraId,
      'numero': numero,
      'caminho': destino,
      'criado_em': batida.millisecondsSinceEpoch,
    });
    // o item passa a ter conteúdo: marca como alterado para sincronizar
    await _db.update('itens', {'atualizado_em': _agora}, where: 'id=?', whereArgs: [itemId]);
    _mudou();
    return Foto(id: id, itemId: itemId, numero: numero, caminho: destino, criadoEm: batida);
  }

  Future<void> excluirFoto(Foto f) async {
    if (f.reinsp) {
      await _db.update('reinsp_fotos', {'excluido': 1, 'atualizado_em': _agora}, where: 'id=?', whereArgs: [f.id]);
      await _apagarArquivo(f.caminho);
      _mudou();
      return;
    }
    await _excluirEmCascata(fotos: 'id = ?', arg: f.id);
  }

  /// Grava as marcações desenhadas na foto (a foto original não muda).
  Future<void> salvarMarcacoes(Foto f, String json) async {
    f.marcacoes = json;
    await _db.update(f.reinsp ? 'reinsp_fotos' : 'fotos', {'marcacoes': json, 'atualizado_em': _agora},
        where: 'id=?', whereArgs: [f.id]);
    _mudou();
  }

  // ---- Reinspeção ----
  Future<List<Reinspecao>> reinspecoes(int obraId) async => (await _db.query('reinspecoes',
          where: 'obra_id=? AND excluido=0', whereArgs: [obraId], orderBy: 'criado_em ASC'))
      .map(Reinspecao.fromMap)
      .toList();

  Future<Reinspecao> reinspecao(int id) async =>
      Reinspecao.fromMap((await _db.query('reinspecoes', where: 'id=?', whereArgs: [id])).first);

  Future<int> criarReinspecao(int obraId, String nome) async {
    final id = await _db.insert('reinspecoes', {..._novo(), 'obra_id': obraId, 'nome': nome});
    _mudou();
    return id;
  }

  Future<void> renomearReinspecao(int id, String nome) async {
    await _db.update('reinspecoes', {'nome': nome, 'atualizado_em': _agora}, where: 'id=?', whereArgs: [id]);
    _mudou();
  }

  Future<void> excluirReinspecao(int id) async {
    final t = _agora;
    final arquivos = <String>[];
    await _db.transaction((x) async {
      const dosItens = 'reinsp_item_id IN (SELECT id FROM reinsp_itens WHERE reinspecao_id = ?)';
      final fs = await x.rawQuery('SELECT caminho FROM reinsp_fotos WHERE excluido = 0 AND $dosItens', [id]);
      arquivos.addAll(fs.map((r) => r['caminho'] as String));
      await x.rawUpdate('UPDATE reinsp_fotos SET excluido = 1, atualizado_em = ? WHERE excluido = 0 AND $dosItens', [t, id]);
      await x.rawUpdate('UPDATE reinsp_itens SET excluido = 1, atualizado_em = ? WHERE excluido = 0 AND reinspecao_id = ?', [t, id]);
      await x.rawUpdate('UPDATE reinspecoes SET excluido = 1, atualizado_em = ? WHERE id = ?', [t, id]);
    });
    for (final c in arquivos) {
      await _apagarArquivo(c);
    }
    _mudou();
  }

  /// Patologias "de verdade" (com descrição ou foto) de uma obra, para a reinspeção.
  static const _itemComConteudo =
      "(TRIM(i.descricao) <> '' OR EXISTS(SELECT 1 FROM fotos f WHERE f.item_id = i.id AND f.excluido = 0))";

  /// Todas as patologias da obra, na ordem área → ambiente → patologia, com o
  /// que já foi registrado nesta reinspeção.
  Future<List<EntradaReinsp>> entradasReinspecao(int reinspId) async {
    final r = await reinspecao(reinspId);
    final rows = await _db.rawQuery('''
      SELECT i.*, ar.nome AS area_nome, am.nome AS amb_nome
      FROM itens i JOIN ambientes am ON am.id = i.ambiente_id JOIN areas ar ON ar.id = am.area_id
      WHERE ar.obra_id = ? AND ar.excluido = 0 AND am.excluido = 0 AND i.excluido = 0 AND $_itemComConteudo
      ORDER BY ar.criado_em, ar.id, am.criado_em, am.id, i.criado_em, i.id''', [r.obraId]);
    final regs = {
      for (final x in await _db.query('reinsp_itens', where: 'reinspecao_id=? AND excluido=0', whereArgs: [reinspId]))
        x['item_id'] as int: x,
    };
    final saida = <EntradaReinsp>[];
    for (final row in rows) {
      final it = Item.fromMap(row);
      it.fotos = await fotos(it.id);
      final reg = regs[it.id];
      saida.add(EntradaReinsp(
        area: row['area_nome'] as String,
        ambiente: row['amb_nome'] as String,
        item: it,
        reinspItemId: reg?['id'] as int?,
        situacao: (reg?['situacao'] as String?) ?? '',
        observacao: (reg?['observacao'] as String?) ?? '',
        fotosNovas: reg == null ? const [] : await fotosReinsp(reg['id'] as int),
      ));
    }
    return saida;
  }

  /// Contagem por situação e período das fotos de cada reinspeção da obra.
  Future<Map<int, ResumoReinsp>> resumoReinspecoes(int obraId) async {
    final total = Sqflite.firstIntValue(await _db.rawQuery('''
      SELECT COUNT(*) FROM itens i JOIN ambientes am ON am.id = i.ambiente_id JOIN areas ar ON ar.id = am.area_id
      WHERE ar.obra_id = ? AND ar.excluido = 0 AND am.excluido = 0 AND i.excluido = 0 AND $_itemComConteudo''',
            [obraId])) ??
        0;
    const vivo = '''x.excluido = 0 AND i.excluido = 0 AND am.excluido = 0 AND ar.excluido = 0''';
    const juntar = '''FROM reinsp_itens x JOIN itens i ON i.id = x.item_id
      JOIN ambientes am ON am.id = i.ambiente_id JOIN areas ar ON ar.id = am.area_id''';
    final saida = <int, ResumoReinsp>{};
    for (final r in await reinspecoes(obraId)) {
      final cont = await _db.rawQuery('''SELECT x.situacao, COUNT(*) AS n $juntar
          WHERE x.reinspecao_id = ? AND $vivo AND x.situacao <> '' GROUP BY x.situacao''', [r.id]);
      final per = (await _db.rawQuery('''SELECT MIN(f.criado_em) AS a, MAX(f.criado_em) AS b
          FROM reinsp_fotos f JOIN reinsp_itens x ON x.id = f.reinsp_item_id
          WHERE x.reinspecao_id = ? AND f.excluido = 0 AND x.excluido = 0''', [r.id])).first;
      DateTime? d(Object? v) => v == null ? null : DateTime.fromMillisecondsSinceEpoch(v as int);
      saida[r.id] = ResumoReinsp(
        total,
        {for (final c in cont) c['situacao'] as String: c['n'] as int},
        d(per['a']),
        d(per['b']),
      );
    }
    return saida;
  }

  /// Cria (se ainda não existe) o registro desta patologia na reinspeção.
  /// O uuid é fixo (reinspeção + patologia): celular e notebook chegam ao mesmo registro.
  Future<int> garantirReinspItem(int reinspId, int itemId) async {
    final ex = await _db.query('reinsp_itens',
        columns: ['id', 'excluido'], where: 'reinspecao_id=? AND item_id=?', whereArgs: [reinspId, itemId]);
    if (ex.isNotEmpty) {
      if (ex.first['excluido'] == 1) {
        await _db.update('reinsp_itens', {'excluido': 0, 'atualizado_em': _agora},
            where: 'id=?', whereArgs: [ex.first['id']]);
      }
      return ex.first['id'] as int;
    }
    final ru = (await _db.query('reinspecoes', columns: ['uuid'], where: 'id=?', whereArgs: [reinspId])).first['uuid'];
    final iu = (await _db.query('itens', columns: ['uuid'], where: 'id=?', whereArgs: [itemId])).first['uuid'];
    return _db.insert('reinsp_itens', {
      ..._novo(),
      'uuid': '${ru}_$iu',
      'reinspecao_id': reinspId,
      'item_id': itemId,
    });
  }

  Future<void> salvarReinspItem(int id, {required String situacao, required String observacao}) async {
    await _db.update('reinsp_itens', {'situacao': situacao, 'observacao': observacao, 'atualizado_em': _agora},
        where: 'id=?', whereArgs: [id]);
    _mudou();
  }

  Future<List<Foto>> fotosReinsp(int reinspItemId) async => (await _db.query('reinsp_fotos',
          where: 'reinsp_item_id=? AND excluido=0', whereArgs: [reinspItemId], orderBy: 'numero ASC'))
      .map(Foto.reinspFromMap)
      .toList();

  /// Foto nova da reinspeção: numerada dentro da reinspeção (R1, R2...).
  Future<Foto> adicionarFotoReinsp(int reinspItemId, File origem) async {
    final r = (await _db.rawQuery('''
      SELECT r.id AS reinsp, r.obra_id AS obra FROM reinsp_itens x JOIN reinspecoes r ON r.id = x.reinspecao_id
      WHERE x.id = ?''', [reinspItemId])).first;
    final numero = (Sqflite.firstIntValue(await _db.rawQuery('''
          SELECT MAX(f.numero) FROM reinsp_fotos f JOIN reinsp_itens x ON x.id = f.reinsp_item_id
          WHERE x.reinspecao_id = ?''', [r['reinsp']])) ?? 0) + 1;
    final pasta = Directory(p.join(pastaObra(r['obra'] as int).path, 'reinsp_${r['reinsp']}'));
    await pasta.create(recursive: true);
    final destino = p.join(pasta.path, 'R_${numero.toString().padLeft(4, '0')}_${_agora}.jpg');
    await origem.copy(destino);
    final batida = await dataDaFoto(destino) ?? DateTime.now();
    if (!Platform.isWindows) {
      try {
        await origem.delete();
      } catch (_) {}
    }
    final id = await _db.insert('reinsp_fotos', {
      ..._novo(),
      'reinsp_item_id': reinspItemId,
      'numero': numero,
      'caminho': destino,
      'criado_em': batida.millisecondsSinceEpoch,
    });
    await _db.update('reinsp_itens', {'atualizado_em': _agora}, where: 'id=?', whereArgs: [reinspItemId]);
    _mudou();
    return Foto(id: id, itemId: reinspItemId, numero: numero, caminho: destino, criadoEm: batida, reinsp: true);
  }

  // ---- Exclusão marcada (propaga para o outro aparelho) ----
  Future<void> _excluirEmCascata({
    String? fotos,
    String? itens,
    String? ambientes,
    String? areas,
    String? obras,
    required int arg,
  }) async {
    final t = _agora;
    final arquivos = <String>[];
    await _db.transaction((x) async {
      if (fotos != null) {
        final fs = await x.rawQuery('SELECT caminho FROM fotos WHERE excluido = 0 AND $fotos', [arg]);
        arquivos.addAll(fs.map((r) => r['caminho'] as String));
        await x.rawUpdate('UPDATE fotos SET excluido = 1, atualizado_em = ? WHERE excluido = 0 AND $fotos', [t, arg]);
      }
      for (final (tabela, onde) in [('itens', itens), ('ambientes', ambientes), ('areas', areas), ('obras', obras)]) {
        if (onde == null) continue;
        await x.rawUpdate('UPDATE $tabela SET excluido = 1, atualizado_em = ? WHERE excluido = 0 AND $onde', [t, arg]);
      }
    });
    for (final c in arquivos) {
      await _apagarArquivo(c);
    }
    _mudou();
  }

  // ---- Resumos (para os painéis) ----

  static const _incompleto =
      "(TRIM(i.recomendacao) = '' OR i.criticidade = '' OR TRIM(i.prazo) = '')";

  /// Resumo de cada obra, pela chave obra_id.
  Future<Map<int, Resumo>> resumoObras() async {
    const amb = 'ambientes am JOIN areas ar ON ar.id = am.area_id';
    const it = 'itens i JOIN ambientes am ON am.id = i.ambiente_id JOIN areas ar ON ar.id = am.area_id';
    const vivo = 'ar.excluido = 0 AND am.excluido = 0';
    final rows = await _db.rawQuery('''
      SELECT o.id AS chave,
        (SELECT COUNT(*) FROM areas ar WHERE ar.obra_id = o.id AND ar.excluido = 0) AS areas,
        (SELECT COUNT(*) FROM $amb WHERE ar.obra_id = o.id AND $vivo) AS ambientes,
        (SELECT COUNT(*) FROM $amb WHERE ar.obra_id = o.id AND $vivo
           AND (am.sem_patologias = 1 OR EXISTS(SELECT 1 FROM itens i WHERE i.ambiente_id = am.id AND i.excluido = 0))) AS inspecionados,
        (SELECT COUNT(*) FROM $it WHERE ar.obra_id = o.id AND $vivo AND i.excluido = 0) AS itens,
        (SELECT COUNT(*) FROM $it WHERE ar.obra_id = o.id AND $vivo AND i.excluido = 0 AND $_incompleto) AS incompletos,
        (SELECT COUNT(*) FROM $it WHERE ar.obra_id = o.id AND $vivo AND i.excluido = 0 AND i.criticidade = 'Crítica') AS criticas,
        (SELECT COUNT(*) FROM fotos f WHERE f.obra_id = o.id AND f.excluido = 0) AS fotos
      FROM obras o WHERE o.excluido = 0''');
    return {for (final r in rows) r['chave'] as int: Resumo.fromMap(r)};
  }

  /// Resumo de cada área de uma obra, pela chave area_id.
  Future<Map<int, Resumo>> resumoAreas(int obraId) async {
    const it = 'itens i JOIN ambientes am ON am.id = i.ambiente_id';
    const vivo = 'am.excluido = 0 AND i.excluido = 0';
    final rows = await _db.rawQuery('''
      SELECT ar.id AS chave, 1 AS areas,
        (SELECT COUNT(*) FROM ambientes am WHERE am.area_id = ar.id AND am.excluido = 0) AS ambientes,
        (SELECT COUNT(*) FROM ambientes am WHERE am.area_id = ar.id AND am.excluido = 0
           AND (am.sem_patologias = 1 OR EXISTS(SELECT 1 FROM itens i WHERE i.ambiente_id = am.id AND i.excluido = 0))) AS inspecionados,
        (SELECT COUNT(*) FROM $it WHERE am.area_id = ar.id AND $vivo) AS itens,
        (SELECT COUNT(*) FROM $it WHERE am.area_id = ar.id AND $vivo AND $_incompleto) AS incompletos,
        (SELECT COUNT(*) FROM $it WHERE am.area_id = ar.id AND $vivo AND i.criticidade = 'Crítica') AS criticas,
        (SELECT COUNT(*) FROM fotos f JOIN itens i ON i.id = f.item_id JOIN ambientes am ON am.id = i.ambiente_id WHERE am.area_id = ar.id AND $vivo AND f.excluido = 0) AS fotos,
        (SELECT MIN(f.criado_em) FROM fotos f JOIN itens i ON i.id = f.item_id JOIN ambientes am ON am.id = i.ambiente_id WHERE am.area_id = ar.id AND $vivo AND f.excluido = 0) AS inicio,
        (SELECT MAX(f.criado_em) FROM fotos f JOIN itens i ON i.id = f.item_id JOIN ambientes am ON am.id = i.ambiente_id WHERE am.area_id = ar.id AND $vivo AND f.excluido = 0) AS fim
      FROM areas ar WHERE ar.obra_id = ? AND ar.excluido = 0''', [obraId]);
    return {for (final r in rows) r['chave'] as int: Resumo.fromMap(r)};
  }

  // ---------------------------------------------------------------------------
  // Sincronia: exportar / importar todos os dados (pelos uuids)
  // ---------------------------------------------------------------------------

  /// Todos os registros (inclusive excluídos), com o pai indicado pelo uuid.
  Future<Map<String, Object?>> exportar() async {
    Future<List<Map<String, Object?>>> q(String sql) async => (await _db.rawQuery(sql)).toList();
    return {
      'versao': 2,
      'obras': await q('SELECT uuid, nome, criado_em, atualizado_em, excluido FROM obras ORDER BY uuid'),
      'areas': await q('''SELECT a.uuid, o.uuid AS pai, a.nome, a.data, a.parecer, a.criado_em, a.atualizado_em, a.excluido
          FROM areas a JOIN obras o ON o.id = a.obra_id ORDER BY a.uuid'''),
      'ambientes': await q('''SELECT a.uuid, p.uuid AS pai, a.nome, a.sem_patologias, a.criado_em, a.atualizado_em, a.excluido
          FROM ambientes a JOIN areas p ON p.id = a.area_id ORDER BY a.uuid'''),
      // itens vazios (recém-criados, sem nada) não vão para a nuvem
      'itens': await q('''SELECT i.uuid, p.uuid AS pai, i.descricao, i.piso, i.parede, i.teto, i.recomendacao,
            i.criticidade, i.prazo, i.observacao, i.data_programada, i.responsavel, i.criado_em, i.atualizado_em, i.excluido
          FROM itens i JOIN ambientes p ON p.id = i.ambiente_id
          WHERE NOT (i.excluido = 0 AND TRIM(i.descricao) = '' AND TRIM(i.recomendacao) = '' AND TRIM(i.observacao) = ''
            AND i.data_programada IS NULL AND TRIM(i.responsavel) = ''
            AND NOT EXISTS(SELECT 1 FROM fotos f WHERE f.item_id = i.id AND f.excluido = 0))
          ORDER BY i.uuid'''),
      'fotos': await q('''SELECT f.uuid, p.uuid AS pai, f.numero, f.marcacoes, f.criado_em, f.atualizado_em, f.excluido
          FROM fotos f JOIN itens p ON p.id = f.item_id ORDER BY f.uuid'''),
      'reinspecoes': await q('''SELECT r.uuid, o.uuid AS pai, r.nome, r.criado_em, r.atualizado_em, r.excluido
          FROM reinspecoes r JOIN obras o ON o.id = r.obra_id ORDER BY r.uuid'''),
      'reinsp_itens': await q('''SELECT x.uuid, r.uuid AS pai, i.uuid AS item, x.situacao, x.observacao,
            x.criado_em, x.atualizado_em, x.excluido
          FROM reinsp_itens x JOIN reinspecoes r ON r.id = x.reinspecao_id JOIN itens i ON i.id = x.item_id
          ORDER BY x.uuid'''),
      'reinsp_fotos': await q('''SELECT f.uuid, p.uuid AS pai, f.numero, f.marcacoes, f.criado_em, f.atualizado_em, f.excluido
          FROM reinsp_fotos f JOIN reinsp_itens p ON p.id = f.reinsp_item_id ORDER BY f.uuid'''),
    };
  }

  /// Junta os dados vindos da nuvem: para cada registro vale a versão mais recente.
  /// Retorna quantos registros mudaram neste aparelho.
  Future<int> importar(Map<String, dynamic> remoto) async {
    var mudou = 0;
    final apagar = <String>[];
    await _db.transaction((x) async {
      Future<int?> idPorUuid(String tabela, String? uuid) async {
        if (uuid == null) return null;
        final r = await x.query(tabela, columns: ['id'], where: 'uuid=?', whereArgs: [uuid]);
        return r.isEmpty ? null : r.first['id'] as int;
      }

      Future<void> mesclar(String tabela, String? tabelaPai, String? colunaPai, List<String> campos,
          {Future<Map<String, Object?>?> Function(Map<String, dynamic> r, int paiId)? extrasNovo}) async {
        for (final r in (remoto[tabela] as List? ?? const []).cast<Map<String, dynamic>>()) {
          final uuid = r['uuid'] as String;
          final temArquivo = tabela == 'fotos' || tabela == 'reinsp_fotos';
          final local = await x.query(tabela, columns: ['id', 'atualizado_em', 'excluido', if (temArquivo) 'caminho'],
              where: 'uuid=?', whereArgs: [uuid]);
          int? paiId;
          if (tabelaPai != null) {
            paiId = await idPorUuid(tabelaPai, r['pai'] as String?);
            if (paiId == null) continue; // pai desconhecido: ignora
          }
          final dados = <String, Object?>{
            for (final c in campos)
              if (r.containsKey(c)) c: r[c], // dados da v1 não têm 'parecer'
            'atualizado_em': r['atualizado_em'],
            'excluido': r['excluido'],
            if (colunaPai != null) colunaPai: paiId,
          };
          if (local.isEmpty) {
            final extras = extrasNovo == null ? const <String, Object?>{} : await extrasNovo(r, paiId!);
            if (extras == null) continue; // referência desconhecida: ignora
            await x.insert(tabela, {...dados, ...extras, 'uuid': uuid, 'criado_em': r['criado_em']});
            mudou++;
          } else if ((r['atualizado_em'] as int) > (local.first['atualizado_em'] as int)) {
            await x.update(tabela, dados, where: 'id=?', whereArgs: [local.first['id']]);
            if (temArquivo && r['excluido'] == 1 && local.first['excluido'] == 0) {
              apagar.add(local.first['caminho'] as String);
            }
            mudou++;
          }
        }
      }

      await mesclar('obras', null, null, ['nome']);
      await mesclar('areas', 'obras', 'obra_id', ['nome', 'data', 'parecer']);
      await mesclar('ambientes', 'areas', 'area_id', ['nome', 'sem_patologias']);
      await mesclar('itens', 'ambientes', 'ambiente_id',
          ['descricao', 'piso', 'parede', 'teto', 'recomendacao', 'criticidade', 'prazo', 'observacao', 'data_programada', 'responsavel']);
      await mesclar('fotos', 'itens', 'item_id', ['numero', 'marcacoes'], extrasNovo: (r, itemId) async {
        final o = await x.rawQuery('''SELECT ar.obra_id FROM itens i JOIN ambientes am ON am.id = i.ambiente_id
            JOIN areas ar ON ar.id = am.area_id WHERE i.id = ?''', [itemId]);
        return {'obra_id': o.first['obra_id'], 'caminho': caminhoSync(r['uuid'] as String)};
      });
      await mesclar('reinspecoes', 'obras', 'obra_id', ['nome']);
      await mesclar('reinsp_itens', 'reinspecoes', 'reinspecao_id', ['situacao', 'observacao'],
          extrasNovo: (r, _) async {
        final item = await idPorUuid('itens', r['item'] as String?);
        return item == null ? null : {'item_id': item};
      });
      await mesclar('reinsp_fotos', 'reinsp_itens', 'reinsp_item_id', ['numero', 'marcacoes'],
          extrasNovo: (r, _) async => {'caminho': caminhoSync(r['uuid'] as String)});
    });
    for (final c in apagar) {
      await _apagarArquivo(c);
    }
    if (mudou > 0) mudancasRemotas.value++;
    return mudou;
  }

  /// Se celular e notebook deram o mesmo número a fotos diferentes da mesma
  /// obra, renumera as mais novas (o número é o "ARQUIVO" do relatório).
  Future<int> corrigirNumeracao() async {
    final dup = await _db.rawQuery('''
      SELECT f.id, f.obra_id FROM fotos f
      WHERE f.excluido = 0 AND EXISTS(
        SELECT 1 FROM fotos g WHERE g.obra_id = f.obra_id AND g.numero = f.numero AND g.excluido = 0
          AND (g.criado_em < f.criado_em OR (g.criado_em = f.criado_em AND g.uuid < f.uuid)))''');
    for (final d in dup) {
      final n = await _proximoNumero(_db, d['obra_id'] as int);
      await _db.update('fotos', {'numero': n, 'atualizado_em': _agora}, where: 'id=?', whereArgs: [d['id']]);
    }
    if (dup.isNotEmpty) mudancasRemotas.value++;
    return dup.length;
  }

  /// Fotos para enviar/baixar: uuid, caminho local e se foi excluída.
  Future<List<({String uuid, String caminho, bool excluido})>> fotosParaSync() async {
    final r = [
      ...await _db.query('fotos', columns: ['uuid', 'caminho', 'excluido']),
      ...await _db.query('reinsp_fotos', columns: ['uuid', 'caminho', 'excluido']),
    ];
    return [
      for (final x in r)
        (uuid: x['uuid'] as String, caminho: x['caminho'] as String, excluido: x['excluido'] == 1),
    ];
  }

  /// Patologias completas mais recentes, usadas como exemplo de estilo para a IA.
  Future<List<Map<String, Object?>>> exemplosEstilo({int limite = 6, int? excetoItem}) => _db.rawQuery('''
      SELECT descricao, recomendacao, criticidade, prazo FROM itens
      WHERE excluido = 0 AND id <> ? AND TRIM(descricao) <> '' AND TRIM(recomendacao) <> ''
        AND criticidade <> '' AND TRIM(prazo) <> ''
      ORDER BY atualizado_em DESC LIMIT ?''', [excetoItem ?? -1, limite]);

  // ---- utilitários ----
  Future<void> _apagarPasta(Directory d) async {
    try {
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {}
  }

  Future<void> _apagarArquivo(String caminho) async {
    try {
      final f = File(caminho);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}
