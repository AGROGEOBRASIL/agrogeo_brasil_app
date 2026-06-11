// lib/modules/geopdf/services/geopdf_store.dart
//
// Índice local (offline) dos GeoPDFs importados. Persiste a lista de metadados
// em SharedPreferences (JSON) e resolve o caminho dos arquivos em runtime
// dentro do diretório `geopdf/` do app.

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/geopdf_map.dart';

class GeoPdfStore {
  GeoPdfStore._();

  static const String _prefsKey = 'geopdf_maps_index_v1';
  static const String _dirName = 'geopdf';

  /// Diretório onde os GeoPDFs ficam guardados (cria se necessário).
  static Future<Directory> mapsDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, _dirName));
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

  /// Carrega o índice de mapas (mais recentes primeiro).
  static Future<List<GeoPdfMap>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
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
    await prefs.setString(_prefsKey, raw);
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
}
