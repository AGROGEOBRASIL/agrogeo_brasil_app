// lib/modules/geopdf/services/measurement_importer.dart
//
// Importa medições de um KML para um GeoPDF: parseia o KML, recalcula
// área/perímetro de cada polígono pelo AreaCalculator (não confia em valores
// do arquivo) e persiste via MeasurementStore. Reusado tanto pela tela do mapa
// (_importKml) quanto pelo roteador de arquivos recebidos do sistema.

import '../models/area_measurement_record.dart';
import '../models/geopdf_map.dart';
import 'area_calculator.dart';
import 'kml_service.dart';
import 'measurement_store.dart';

/// Resultado de uma importação de KML: lista atualizada + contadores.
class KmlImportOutcome {
  /// Lista completa de medições do mapa após a importação.
  final List<AreaMeasurementRecord> saved;

  /// Quantas medições foram efetivamente importadas (polígonos com 3+ vért.).
  final int imported;

  /// Quantas caíram fora do extent geográfico do mapa aberto.
  final int outside;

  const KmlImportOutcome({
    required this.saved,
    required this.imported,
    required this.outside,
  });
}

class MeasurementImporter {
  MeasurementImporter._();

  /// Parseia [content] (KML) e salva cada polígono como medição em [map],
  /// recalculando área/perímetro. Lança [FormatException] se o XML for
  /// inválido. Polígonos com menos de 3 vértices são ignorados.
  static Future<KmlImportOutcome> importKmlString(
      GeoPdfMap map, String content) async {
    final polys = KmlService.parse(content); // pode lançar FormatException
    final base = DateTime.now().millisecondsSinceEpoch;
    var recs = await MeasurementStore.loadAll(map.id);
    int imported = 0, outside = 0;

    for (int i = 0; i < polys.length; i++) {
      final poly = polys[i];
      if (poly.verticesLatLon.length < 3) continue;
      final m = AreaCalculator.fromLatLon(poly.verticesLatLon);
      final name = (poly.name == null || poly.name!.trim().isEmpty)
          ? 'Importado ${i + 1}'
          : poly.name!.trim();
      final rec = AreaMeasurementRecord(
        id: '${base + i}',
        name: name,
        createdAtMillis: base + i,
        verticesLatLon: poly.verticesLatLon,
        areaSqMeters: m.areaSqMeters,
        perimeterMeters: m.perimeterMeters,
      );
      recs = await MeasurementStore.add(map.id, rec);
      imported++;
      if (isOutsideExtent(map, poly.verticesLatLon)) outside++;
    }

    return KmlImportOutcome(saved: recs, imported: imported, outside: outside);
  }

  /// Centroide do polígono fora do extent geográfico do mapa?
  static bool isOutsideExtent(GeoPdfMap map, List<List<double>> verts) {
    if (!map.hasExtent || verts.isEmpty) return false;
    double sLat = 0, sLon = 0;
    for (final p in verts) {
      sLat += p[0];
      sLon += p[1];
    }
    final lat = sLat / verts.length, lon = sLon / verts.length;
    return lat < map.minLat! ||
        lat > map.maxLat! ||
        lon < map.minLon! ||
        lon > map.maxLon!;
  }

  /// Mensagem amigável para o snackbar a partir do resultado.
  static String summaryMessage(KmlImportOutcome o) {
    if (o.imported == 0) return 'Nenhum polígono encontrado neste KML.';
    var msg = o.imported == 1
        ? '1 medição importada.'
        : '${o.imported} medições importadas.';
    if (o.outside > 0) {
      msg += o.outside == 1
          ? ' 1 está fora deste mapa.'
          : ' ${o.outside} estão fora deste mapa.';
    }
    return msg;
  }
}
