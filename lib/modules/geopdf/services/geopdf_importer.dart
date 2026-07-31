// lib/modules/geopdf/services/geopdf_importer.dart
//
// Importa um GeoPDF escolhido pelo usuário: copia o arquivo para o diretório
// `geopdf/` do app (offline) e lê o georreferenciamento ISO32000 para guardar
// um resumo (EPSG + extensão geográfica). O arquivo é importado mesmo sem
// georreferenciamento, ficando marcado para aviso na tela do mapa.

import 'dart:io';

import 'package:crypto/crypto.dart';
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

  /// true quando o arquivo já estava importado (dedup por hash): [map] é o
  /// mapa EXISTENTE e nenhuma cópia nova foi criada.
  final bool alreadyExisted;

  const GeoPdfImportResult._(
      {this.map, this.cancelled = false, this.error, this.alreadyExisted = false});

  factory GeoPdfImportResult.success(GeoPdfMap map) =>
      GeoPdfImportResult._(map: map);
  factory GeoPdfImportResult.duplicate(GeoPdfMap map) =>
      GeoPdfImportResult._(map: map, alreadyExisted: true);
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

    // Dedup por conteúdo: o MESMO arquivo importado de novo (retomada
    // pós-login, "Abrir com" repetido) devolve o mapa existente em vez de
    // criar cópia.
    final srcBytes = await src.readAsBytes();
    final fileHash = sha256.convert(srcBytes).toString();
    final existente = await GeoPdfStore.findByHash(fileHash);
    if (existente != null) {
      return GeoPdfImportResult.duplicate(existente);
    }

    final id = DateTime.now().millisecondsSinceEpoch.toString();
    final baseName = originalName ?? p.basename(src.path);
    final title = _titleFromName(baseName);
    final storedName = '${id}_${_sanitize(baseName)}';

    // Copia para o diretório do app.
    final dir = await GeoPdfStore.mapsDir();
    final dest = File(p.join(dir.path, storedName));
    await dest.writeAsBytes(srcBytes, flush: true);

    final sizeBytes = await dest.length();

    // Lê o georreferenciamento (não fatal: importa mesmo sem georef, mas
    // guarda o MOTIVO da falha para a UI mostrar em vez de falhar em silêncio).
    bool isGeoref = false;
    int? epsg;
    String? georefError;
    double? minLat, maxLat, minLon, maxLon;
    try {
      final bytes = srcBytes;
      final GeoRegistration reg = GeoPdfGeoParser.parseBytes(bytes);
      epsg = reg.epsg;
      if (reg.gpts.isNotEmpty) {
        final lats = reg.gpts.map((g) => g[0]);
        final lons = reg.gpts.map((g) => g[1]);
        minLat = lats.reduce((a, b) => a < b ? a : b);
        maxLat = lats.reduce((a, b) => a > b ? a : b);
        minLon = lons.reduce((a, b) => a < b ? a : b);
        maxLon = lons.reduce((a, b) => a > b ? a : b);
      }
      if (!reg.isValid) {
        georefError = 'Pontos de controle insuficientes '
            '(${reg.gpts.length} em /GPTS; mínimo 3).';
      } else if (reg.epsg != null && reg.epsg != 4326) {
        // Todo o pipeline (GeoAffine/GPS/UTM) assume /GPTS em lat/lon WGS84.
        // Um GeoPDF em CRS projetado seria plotado errado sem aviso.
        georefError = 'Sistema de coordenadas não suportado '
            '(EPSG:${reg.epsg}). Exporte o GeoPDF em WGS84 (EPSG:4326).';
      } else {
        isGeoref = true;
      }
    } on GeoPdfParseException catch (e) {
      georefError = e.message;
    } catch (e) {
      georefError = 'Falha ao ler o georreferenciamento: $e';
    }

    final map = GeoPdfMap(
      id: id,
      title: title,
      fileName: storedName,
      sizeBytes: sizeBytes,
      importedAtMillis: int.parse(id),
      isGeoreferenced: isGeoref,
      georefError: isGeoref ? null : georefError,
      epsg: epsg,
      minLat: minLat,
      maxLat: maxLat,
      minLon: minLon,
      maxLon: maxLon,
      fileHash: fileHash,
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
