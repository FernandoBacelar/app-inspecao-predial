import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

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
  Area({required this.id, required this.obraId, required this.nome, required this.data});

  factory Area.fromMap(Map<String, Object?> m) => Area(
        id: m['id'] as int,
        obraId: m['obra_id'] as int,
        nome: m['nome'] as String,
        data: DateTime.fromMillisecondsSinceEpoch(m['data'] as int),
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
  final int itemId;
  final int numero;
  final String caminho;
  final DateTime criadoEm;
  Foto({required this.id, required this.itemId, required this.numero, required this.caminho, required this.criadoEm});

  factory Foto.fromMap(Map<String, Object?> m) => Foto(
        id: m['id'] as int,
        itemId: m['item_id'] as int,
        numero: m['numero'] as int,
        caminho: m['caminho'] as String,
        criadoEm: DateTime.fromMillisecondsSinceEpoch(m['criado_em'] as int),
      );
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
    required this.criadoEm,
    this.fotos = const [],
  });

  bool get incompleto =>
      recomendacao.trim().isEmpty || criticidade.isEmpty || prazo.trim().isEmpty;

  bool get vazio => descricao.trim().isEmpty && fotos.isEmpty && recomendacao.trim().isEmpty;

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
        criadoEm: DateTime.fromMillisecondsSinceEpoch(m['criado_em'] as int),
      );
}

/// Números de uma obra ou área, para os painéis.
class Resumo {
  final int areas, ambientes, inspecionados, itens, incompletos, criticas, fotos;
  const Resumo({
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
      );

  Resumo operator +(Resumo o) => Resumo(
        areas: areas + o.areas,
        ambientes: ambientes + o.ambientes,
        inspecionados: inspecionados + o.inspecionados,
        itens: itens + o.itens,
        incompletos: incompletos + o.incompletos,
        criticas: criticas + o.criticas,
        fotos: fotos + o.fotos,
      );
}

// ---------------------------------------------------------------------------
// Banco local (SQLite) + pasta de fotos
// ---------------------------------------------------------------------------

class Db {
  Db._();
  static final Db i = Db._();

  late Database _db;
  late Directory _base;

  Directory get base => _base;

  Future<void> abrir() async {
    _base = await getApplicationDocumentsDirectory();
    _db = await openDatabase(
      p.join(_base.path, 'inspecao.db'),
      version: 1,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, v) async {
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
      },
    );
  }

  int get _agora => DateTime.now().millisecondsSinceEpoch;

  // ---- Obras ----
  Future<List<Obra>> obras() async =>
      (await _db.query('obras', orderBy: 'criado_em DESC')).map(Obra.fromMap).toList();

  Future<Obra> obra(int id) async =>
      Obra.fromMap((await _db.query('obras', where: 'id=?', whereArgs: [id])).first);

  Future<int> criarObra(String nome) =>
      _db.insert('obras', {'nome': nome, 'criado_em': _agora});

  Future<void> renomearObra(int id, String nome) =>
      _db.update('obras', {'nome': nome}, where: 'id=?', whereArgs: [id]);

  Future<void> excluirObra(int id) async {
    await _db.delete('obras', where: 'id=?', whereArgs: [id]);
    await _apagarPasta(pastaObra(id));
  }

  // ---- Áreas ----
  Future<List<Area>> areas(int obraId) async => (await _db.query('areas',
          where: 'obra_id=?', whereArgs: [obraId], orderBy: 'criado_em ASC'))
      .map(Area.fromMap)
      .toList();

  Future<Area> area(int id) async =>
      Area.fromMap((await _db.query('areas', where: 'id=?', whereArgs: [id])).first);

  Future<int> criarArea(int obraId, String nome) => _db.insert('areas',
      {'obra_id': obraId, 'nome': nome, 'data': _agora, 'criado_em': _agora});

  Future<void> atualizarArea(int id, {String? nome, DateTime? data}) => _db.update(
      'areas',
      {
        if (nome != null) 'nome': nome,
        if (data != null) 'data': data.millisecondsSinceEpoch,
      },
      where: 'id=?',
      whereArgs: [id]);

  Future<void> excluirArea(Area a) async {
    await _db.delete('areas', where: 'id=?', whereArgs: [a.id]);
    await _apagarPasta(Directory(p.join(pastaObra(a.obraId).path, 'area_${a.id}')));
  }

  // ---- Ambientes ----
  Future<List<Ambiente>> ambientes(int areaId) async {
    final rows = await _db.rawQuery('''
      SELECT a.*,
        (SELECT COUNT(*) FROM itens i WHERE i.ambiente_id = a.id) AS qtd_itens,
        (SELECT COUNT(*) FROM itens i WHERE i.ambiente_id = a.id AND
           (TRIM(i.recomendacao) = '' OR i.criticidade = '' OR TRIM(i.prazo) = '')) AS qtd_incompletos
      FROM ambientes a WHERE a.area_id = ? ORDER BY a.criado_em ASC''', [areaId]);
    return rows.map(Ambiente.fromMap).toList();
  }

  Future<Ambiente> ambiente(int id) async =>
      Ambiente.fromMap((await _db.query('ambientes', where: 'id=?', whereArgs: [id])).first);

  Future<int> criarAmbiente(int areaId, String nome) => _db.insert(
      'ambientes', {'area_id': areaId, 'nome': nome, 'sem_patologias': 0, 'criado_em': _agora});

  Future<void> atualizarAmbiente(int id, {String? nome, bool? semPatologias}) => _db.update(
      'ambientes',
      {
        if (nome != null) 'nome': nome,
        if (semPatologias != null) 'sem_patologias': semPatologias ? 1 : 0,
      },
      where: 'id=?',
      whereArgs: [id]);

  Future<void> excluirAmbiente(int id) async {
    final fotos = await _db.rawQuery(
        'SELECT f.caminho FROM fotos f JOIN itens i ON i.id = f.item_id WHERE i.ambiente_id = ?',
        [id]);
    await _db.delete('ambientes', where: 'id=?', whereArgs: [id]);
    for (final f in fotos) {
      await _apagarArquivo(f['caminho'] as String);
    }
  }

  /// Nomes já usados (para sugerir ao criar), mais usados primeiro.
  Future<List<String>> nomesUsados(String tabela) async {
    final rows = await _db.rawQuery(
        'SELECT nome, COUNT(*) c FROM $tabela GROUP BY nome ORDER BY c DESC, nome LIMIT 40');
    return rows.map((r) => r['nome'] as String).toList();
  }

  // ---- Itens (patologias) ----
  Future<List<Item>> itens(int ambienteId) async {
    final rows = await _db.query('itens',
        where: 'ambiente_id=?', whereArgs: [ambienteId], orderBy: 'criado_em ASC');
    final itens = rows.map(Item.fromMap).toList();
    for (final it in itens) {
      it.fotos = await fotos(it.id);
    }
    return itens;
  }

  Future<Item> item(int id) async {
    final it = Item.fromMap((await _db.query('itens', where: 'id=?', whereArgs: [id])).first);
    it.fotos = await fotos(id);
    return it;
  }

  Future<int> criarItem(int ambienteId) async {
    final id = await _db.insert('itens', {'ambiente_id': ambienteId, 'criado_em': _agora});
    // Se havia patologia, não faz sentido continuar "sem patologias"
    await atualizarAmbiente(ambienteId, semPatologias: false);
    return id;
  }

  Future<void> salvarItem(Item it) => _db.update(
      'itens',
      {
        'descricao': it.descricao,
        'piso': it.piso ? 1 : 0,
        'parede': it.parede ? 1 : 0,
        'teto': it.teto ? 1 : 0,
        'recomendacao': it.recomendacao,
        'criticidade': it.criticidade,
        'prazo': it.prazo,
      },
      where: 'id=?',
      whereArgs: [it.id]);

  Future<void> excluirItem(int id) async {
    final fs = await fotos(id);
    await _db.delete('itens', where: 'id=?', whereArgs: [id]);
    for (final f in fs) {
      await _apagarArquivo(f.caminho);
    }
  }

  // ---- Fotos ----
  Future<List<Foto>> fotos(int itemId) async => (await _db.query('fotos',
          where: 'item_id=?', whereArgs: [itemId], orderBy: 'numero ASC'))
      .map(Foto.fromMap)
      .toList();

  Directory pastaObra(int obraId) => Directory(p.join(_base.path, 'fotos', 'obra_$obraId'));

  /// Copia a foto tirada para a pasta do app (obra/área/ambiente) e numera.
  Future<Foto> adicionarFoto(int itemId, File origem) async {
    final r = (await _db.rawQuery('''
      SELECT am.id AS amb, ar.id AS area, ar.obra_id AS obra
      FROM itens i JOIN ambientes am ON am.id = i.ambiente_id
      JOIN areas ar ON ar.id = am.area_id WHERE i.id = ?''', [itemId])).first;
    final obraId = r['obra'] as int;

    final numero = await _db.transaction((txn) async {
      final mx = Sqflite.firstIntValue(
              await txn.rawQuery('SELECT MAX(numero) FROM fotos WHERE obra_id = ?', [obraId])) ??
          0;
      return mx + 1;
    });

    final pasta = Directory(p.join(pastaObra(obraId).path, 'area_${r['area']}', 'amb_${r['amb']}'));
    await pasta.create(recursive: true);
    final destino = p.join(pasta.path, 'FOTO_${numero.toString().padLeft(4, '0')}.jpg');
    await origem.copy(destino);
    try {
      await origem.delete();
    } catch (_) {}

    final id = await _db.insert('fotos', {
      'item_id': itemId,
      'obra_id': obraId,
      'numero': numero,
      'caminho': destino,
      'criado_em': _agora,
    });
    return Foto(id: id, itemId: itemId, numero: numero, caminho: destino, criadoEm: DateTime.now());
  }

  Future<void> excluirFoto(Foto f) async {
    await _db.delete('fotos', where: 'id=?', whereArgs: [f.id]);
    await _apagarArquivo(f.caminho);
  }

  // ---- Resumos (para os painéis) ----

  static const _incompleto =
      "(TRIM(i.recomendacao) = '' OR i.criticidade = '' OR TRIM(i.prazo) = '')";

  /// Resumo de cada obra, pela chave obra_id.
  Future<Map<int, Resumo>> resumoObras() async {
    final rows = await _db.rawQuery('''
      SELECT o.id AS chave,
        (SELECT COUNT(*) FROM areas ar WHERE ar.obra_id = o.id) AS areas,
        (SELECT COUNT(*) FROM ambientes am JOIN areas ar ON ar.id = am.area_id WHERE ar.obra_id = o.id) AS ambientes,
        (SELECT COUNT(*) FROM ambientes am JOIN areas ar ON ar.id = am.area_id WHERE ar.obra_id = o.id
           AND (am.sem_patologias = 1 OR EXISTS(SELECT 1 FROM itens i WHERE i.ambiente_id = am.id))) AS inspecionados,
        (SELECT COUNT(*) FROM itens i JOIN ambientes am ON am.id = i.ambiente_id JOIN areas ar ON ar.id = am.area_id WHERE ar.obra_id = o.id) AS itens,
        (SELECT COUNT(*) FROM itens i JOIN ambientes am ON am.id = i.ambiente_id JOIN areas ar ON ar.id = am.area_id WHERE ar.obra_id = o.id AND $_incompleto) AS incompletos,
        (SELECT COUNT(*) FROM itens i JOIN ambientes am ON am.id = i.ambiente_id JOIN areas ar ON ar.id = am.area_id WHERE ar.obra_id = o.id AND i.criticidade = 'Crítica') AS criticas,
        (SELECT COUNT(*) FROM fotos f WHERE f.obra_id = o.id) AS fotos
      FROM obras o''');
    return {for (final r in rows) r['chave'] as int: Resumo.fromMap(r)};
  }

  /// Resumo de cada área de uma obra, pela chave area_id.
  Future<Map<int, Resumo>> resumoAreas(int obraId) async {
    final rows = await _db.rawQuery('''
      SELECT ar.id AS chave, 1 AS areas,
        (SELECT COUNT(*) FROM ambientes am WHERE am.area_id = ar.id) AS ambientes,
        (SELECT COUNT(*) FROM ambientes am WHERE am.area_id = ar.id
           AND (am.sem_patologias = 1 OR EXISTS(SELECT 1 FROM itens i WHERE i.ambiente_id = am.id))) AS inspecionados,
        (SELECT COUNT(*) FROM itens i JOIN ambientes am ON am.id = i.ambiente_id WHERE am.area_id = ar.id) AS itens,
        (SELECT COUNT(*) FROM itens i JOIN ambientes am ON am.id = i.ambiente_id WHERE am.area_id = ar.id AND $_incompleto) AS incompletos,
        (SELECT COUNT(*) FROM itens i JOIN ambientes am ON am.id = i.ambiente_id WHERE am.area_id = ar.id AND i.criticidade = 'Crítica') AS criticas,
        (SELECT COUNT(*) FROM fotos f JOIN itens i ON i.id = f.item_id JOIN ambientes am ON am.id = i.ambiente_id WHERE am.area_id = ar.id) AS fotos
      FROM areas ar WHERE ar.obra_id = ?''', [obraId]);
    return {for (final r in rows) r['chave'] as int: Resumo.fromMap(r)};
  }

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
