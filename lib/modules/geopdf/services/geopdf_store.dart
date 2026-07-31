// lib/modules/geopdf/services/geopdf_store.dart
//
// Índice local (offline) dos GeoPDFs importados. Persiste a lista de metadados
// em SharedPreferences (JSON) e resolve o caminho dos arquivos em runtime
// dentro do diretório `geopdf/<escopo>/` do app.
//
// ESCOPO POR USUÁRIO (Prompt 2): índice e arquivos são separados por uid
// (GeoPdfSession.escopo), para um usuário não ver os mapas de outro no mesmo
// aparelho. Dados importados antes dessa separação (índice/arquivos "legados"
// na raiz `geopdf/`) são migrados uma única vez para o escopo do primeiro
// usuário logado que abrir o módulo — na prática, quem os importou.
// Nenhuma operação aqui depende de rede: tudo funciona em modo avião.

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/geopdf_map.dart';
import 'geopdf_session.dart';

class GeoPdfStore {
  GeoPdfStore._();

  static const String _prefsKeyBase = 'geopdf_maps_index_v1';
  static const String _dirName = 'geopdf';

  /// Chave do índice do escopo atual. O escopo legado ('local') usa a chave
  /// original, para compatibilidade com instalações existentes.
  static String _prefsKey(String escopo) =>
      escopo == 'local' ? _prefsKeyBase : '$_prefsKeyBase::$escopo';

  /// Diretório dos GeoPDFs do escopo atual (cria se necessário). O escopo
  /// legado usa a raiz `geopdf/` original.
  static Future<Directory> mapsDir() async {
    final base = await getApplicationDocumentsDirectory();
    final escopo = GeoPdfSession.escopo;
    final dir = Directory(escopo == 'local'
        ? p.join(base.path, _dirName)
        : p.join(base.path, _dirName, escopo));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Resolve o arquivo de um mapa no diretório atual do app.
  static Future<File> fileFor(GeoPdfMap map) async {
    final dir = await mapsDir();
    return File(p.join(dir.path, map.fileName));
  }

  /// Migra o índice/arquivos legados (pré-separação por uid) para o escopo
  /// logado atual. Roda no máximo uma vez: depois da migração a chave legada
  /// é removida. Sem usuário logado não migra nada.
  static Future<void> _migrarLegadoSePreciso(
      SharedPreferences prefs, String escopo) async {
    if (escopo == 'local') return;
    final legado = prefs.getString(_prefsKeyBase);
    if (legado == null || legado.isEmpty) return;

    try {
      // Move os arquivos da raiz geopdf/ para geopdf/<escopo>/.
      final base = await getApplicationDocumentsDirectory();
      final dirLegado = Directory(p.join(base.path, _dirName));
      final dirNovo = Directory(p.join(base.path, _dirName, escopo));
      if (!await dirNovo.exists()) await dirNovo.create(recursive: true);

      final list = (jsonDecode(legado) as List)
          .map((e) => GeoPdfMap.fromJson(e as Map<String, dynamic>))
          .toList();
      for (final m in list) {
        final src = File(p.join(dirLegado.path, m.fileName));
        final dst = File(p.join(dirNovo.path, m.fileName));
        if (await src.exists() && !await dst.exists()) {
          await src.rename(dst.path);
        }
      }

      // Funde com o que o escopo já tiver (normalmente vazio).
      final atualRaw = prefs.getString(_prefsKey(escopo));
      final atuais = <GeoPdfMap>[];
      if (atualRaw != null && atualRaw.isNotEmpty) {
        atuais.addAll((jsonDecode(atualRaw) as List)
            .map((e) => GeoPdfMap.fromJson(e as Map<String, dynamic>)));
      }
      final ids = atuais.map((m) => m.id).toSet();
      atuais.addAll(list.where((m) => !ids.contains(m.id)));

      await prefs.setString(
          _prefsKey(escopo), jsonEncode(atuais.map((m) => m.toJson()).toList()));
      await prefs.remove(_prefsKeyBase);
    } catch (_) {
      // Migração falhou (ex.: disco): mantém o legado intacto para tentar de
      // novo na próxima abertura — nunca perder mapa do usuário.
    }
  }

  /// Carrega o índice de mapas do escopo atual (mais recentes primeiro).
  static Future<List<GeoPdfMap>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final escopo = GeoPdfSession.escopo;
    await _migrarLegadoSePreciso(prefs, escopo);
    final raw = prefs.getString(_prefsKey(escopo));
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = (jsonDecode(raw) as List)
          .map((e) => GeoPdfMap.fromJson(e as Map<String, dynamic>))
          .toList();
      list.sort((a, b) => b.importedAtMillis.compareTo(a.importedAtMillis));
      return list;
    } catch (_) {
      return [];
    }
  }

  static Future<void> _saveAll(List<GeoPdfMap> maps) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = jsonEncode(maps.map((m) => m.toJson()).toList());
    await prefs.setString(_prefsKey(GeoPdfSession.escopo), raw);
  }

  /// Adiciona (ou substitui pelo mesmo id) um mapa no índice.
  static Future<void> add(GeoPdfMap map) async {
    final maps = await loadAll();
    maps.removeWhere((m) => m.id == map.id);
    maps.add(map);
    await _saveAll(maps);
  }

  /// Atualiza um mapa existente (ex.: renomear).
  static Future<void> update(GeoPdfMap map) async {
    final maps = await loadAll();
    final i = maps.indexWhere((m) => m.id == map.id);
    if (i >= 0) {
      maps[i] = map;
      await _saveAll(maps);
    }
  }

  /// Remove o mapa do índice e apaga o arquivo do disco.
  static Future<void> remove(GeoPdfMap map) async {
    final maps = await loadAll();
    maps.removeWhere((m) => m.id == map.id);
    await _saveAll(maps);
    try {
      final f = await fileFor(map);
      if (await f.exists()) await f.delete();
    } catch (_) {
      // arquivo já ausente — ignora.
    }
  }

  /// Procura um mapa já importado com o mesmo hash de conteúdo (dedup).
  static Future<GeoPdfMap?> findByHash(String fileHash) async {
    if (fileHash.isEmpty) return null;
    final maps = await loadAll();
    for (final m in maps) {
      if (m.fileHash == fileHash) return m;
    }
    return null;
  }
}
