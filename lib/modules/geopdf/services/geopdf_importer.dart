// lib/modules/geopdf/services/geopdf_importer.dart
//
// Importa um GeoPDF escolhido pelo usuário: copia o arquivo para o diretório
// `geopdf/` do app (offline) e lê o georreferenciamento ISO32000 para guardar
// um resumo (EPSG + extensão geográfica). O arquivo é importado mesmo sem
// georreferenciamento, ficando marcado para aviso na tela do mapa.

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;

import '../models/geo_registration.dart';
import '../models/geopdf_map.dart';
import 'geopdf_geo_parser.dart';
import 'geopdf_store.dart';

/// Resultado de uma tentativa de importação.
class GeoPdfImportResult {
  final GeoPdfMap? map;
  final bool cancelled;
  final String? error;

  const GeoPdfImportResult._({this.map, this.cancelled = false, this.error});

  factory GeoPdfImportResult.success(GeoPdfMap map) =>
      GeoPdfImportResult._(map: map);
  factory GeoPdfImportResult.cancelled() =>
      const GeoPdfImportResult._(cancelled: true);
  factory GeoPdfImportResult.failure(String error) =>
      GeoPdfImportResult._(error: error);

  bool get isSuccess => map != null;
}

class GeoPdfImporter {
  GeoPdfImporter._();

  /// Abre o seletor de arquivos, importa o PDF e devolve o resultado.
  static Future<GeoPdfImportResult> importFromPicker() async {
    FilePickerResult? picked;
    try {
      picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
        withData: false,
      );
    } catch (e) {
      return GeoPdfImportResult.failure('Falha ao abrir o seletor: $e');
    }

    if (picked == null || picked.files.isEmpty) {
      return GeoPdfImportResult.cancelled();
    }

    final file = picked.files.single;
    final srcPath = file.path;
    if (srcPath == null) {
      return GeoPdfImportResult.failure(
          'Não foi possível acessar o arquivo selecionado.');
    }

    try {
      return await importFromFile(File(srcPath), originalName: file.name);
    } catch (e) {
      return GeoPdfImportResult.failure('Erro ao importar: $e');
    }
  }

  /// Importa a partir de um [File] já no disco (também usado em testes).
  static Future<GeoPdfImportResult> importFromFile(
    File src, {
    String? originalName,
  }) async {
    if (!await src.exists()) {
      return GeoPdfImportResult.failure('Arquivo não encontrado.');
    }

    final id = DateTime.now().millisecondsSinceEpoch.toString();
    final baseName = originalName ?? p.basename(src.path);
    final title = _titleFromName(baseName);
    final storedName = '${id}_${_sanitize(baseName)}';

    // Copia para o diretório do app.
    final dir = await GeoPdfStore.mapsDir();
    final dest = File(p.join(dir.path, storedName));
    await src.copy(dest.path);

    final sizeBytes = await dest.length();

    // Lê o georreferenciamento (não fatal: importa mesmo sem georef).
    bool isGeoref = false;
    int? epsg;
    double? minLat, maxLat, minLon, maxLon;
    try {
      final bytes = await dest.readAsBytes();
      final GeoRegistration reg = GeoPdfGeoParser.parseBytes(bytes);
      isGeoref = reg.isValid;
      epsg = reg.epsg;
      if (reg.gpts.isNotEmpty) {
        final lats = reg.gpts.map((g) => g[0]);
        final lons = reg.gpts.map((g) => g[1]);
        minLat = lats.reduce((a, b) => a < b ? a : b);
        maxLat = lats.reduce((a, b) => a > b ? a : b);
        minLon = lons.reduce((a, b) => a < b ? a : b);
        maxLon = lons.reduce((a, b) => a > b ? a : b);
      }
    } catch (_) {
      isGeoref = false;
    }

    final map = GeoPdfMap(
      id: id,
      title: title,
      fileName: storedName,
      sizeBytes: sizeBytes,
      importedAtMillis: int.parse(id),
      isGeoreferenced: isGeoref,
      epsg: epsg,
      minLat: minLat,
      maxLat: maxLat,
      minLon: minLon,
      maxLon: maxLon,
    );

    await GeoPdfStore.add(map);
    return GeoPdfImportResult.success(map);
  }

  static String _titleFromName(String name) {
    final base = p.basenameWithoutExtension(name).trim();
    return base.isEmpty ? 'Mapa' : base;
  }

  static String _sanitize(String name) {
    var s = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_').trim();
    if (!s.toLowerCase().endsWith('.pdf')) s = '$s.pdf';
    return s;
  }
}
