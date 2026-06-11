// lib/modules/geopdf/services/measurement_store.dart
//
// Persistência das medições de área salvas, POR MAPA. Cada GeoPDF tem seu
// arquivo `measurements_<mapId>.json` no diretório `geopdf/` do app (mesmo
// diretório dos PDFs, resolvido em runtime via GeoPdfStore.mapsDir()).
//
// Mantém o padrão do GeoPdfStore: load/save de uma lista em JSON, com add/
// update/remove. Falhas de leitura retornam lista vazia (offline-first).

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/area_measurement_record.dart';
import 'geopdf_store.dart';

class MeasurementStore {
  MeasurementStore._();

  static Future<File> _fileFor(String mapId) async {
    final dir = await GeoPdfStore.mapsDir();
    return File(p.join(dir.path, 'measurements_$mapId.json'));
  }

  /// Carrega as medições de um mapa (mais recentes primeiro).
  static Future<List<AreaMeasurementRecord>> loadAll(String mapId) async {
    try {
      final f = await _fileFor(mapId);
      if (!await f.exists()) return [];
      final raw = await f.readAsString();
      if (raw.isEmpty) return [];
      final list = (jsonDecode(raw) as List)
          .map((e) =>
              AreaMeasurementRecord.fromJson(e as Map<String, dynamic>))
          .toList();
      list.sort((a, b) => b.createdAtMillis.compareTo(a.createdAtMillis));
      return list;
    } catch (_) {
      return [];
    }
  }

  static Future<void> _saveAll(
      String mapId, List<AreaMeasurementRecord> recs) async {
    final f = await _fileFor(mapId);
    final raw = jsonEncode(recs.map((r) => r.toJson()).toList());
    await f.writeAsString(raw, flush: true);
  }

  /// Adiciona (ou substitui pelo mesmo id) uma medição.
  static Future<List<AreaMeasurementRecord>> add(
      String mapId, AreaMeasurementRecord rec) async {
    final recs = await loadAll(mapId);
    recs.removeWhere((r) => r.id == rec.id);
    recs.add(rec);
    recs.sort((a, b) => b.createdAtMillis.compareTo(a.createdAtMillis));
    await _saveAll(mapId, recs);
    return recs;
  }

  /// Atualiza uma medição existente (renomear, mostrar/ocultar).
  static Future<List<AreaMeasurementRecord>> update(
      String mapId, AreaMeasurementRecord rec) async {
    final recs = await loadAll(mapId);
    final i = recs.indexWhere((r) => r.id == rec.id);
    if (i >= 0) {
      recs[i] = rec;
      await _saveAll(mapId, recs);
    }
    return recs;
  }

  /// Remove uma medição.
  static Future<List<AreaMeasurementRecord>> remove(
      String mapId, String recId) async {
    final recs = await loadAll(mapId);
    recs.removeWhere((r) => r.id == recId);
    await _saveAll(mapId, recs);
    return recs;
  }
}
