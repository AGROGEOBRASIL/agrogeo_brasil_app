// lib/modules/geopdf/services/area_calculator.dart
//
// Cálculo de área e perímetro de um polígono de medição (estilo Avenza).
//
// A área é calculada pela fórmula de Shoelace (Gauss) sobre as coordenadas
// UTM (E/N em METROS) — nunca em lat/lon nem em pixels. Como os mapas são
// locais (mesma zona UTM), a distorção da projeção é desprezível para uso de
// campo. O resultado sai em m²; hectares = m² / 10.000.
//
// O perímetro é a soma das distâncias euclidianas entre vértices consecutivos
// (também em metros UTM), fechando o anel quando há 3+ vértices.

import 'dart:math' as math;

import 'coordinate_service.dart';

/// Resultado de uma medição: área (m²/ha), perímetro (m) e nº de vértices.
class AreaMeasurement {
  final double areaSqMeters;
  final double perimeterMeters;
  final int vertexCount;

  const AreaMeasurement({
    required this.areaSqMeters,
    required this.perimeterMeters,
    required this.vertexCount,
  });

  /// Vazia (sem vértices).
  static const AreaMeasurement empty =
      AreaMeasurement(areaSqMeters: 0, perimeterMeters: 0, vertexCount: 0);

  /// Área em hectares (1 ha = 10.000 m²).
  double get hectares => areaSqMeters / 10000.0;

  /// Polígono fechado (3+ vértices) tem área significativa.
  bool get isClosedPolygon => vertexCount >= 3;

  @override
  String toString() => 'AreaMeasurement(${hectares.toStringAsFixed(4)} ha, '
      'perim ${perimeterMeters.toStringAsFixed(1)} m, $vertexCount vért.)';
}

class AreaCalculator {
  AreaCalculator._();

  /// Calcula área (Shoelace) e perímetro a partir de vértices já em UTM (E/N).
  /// O polígono é fechado implicitamente (último liga ao primeiro) quando há
  /// 3+ vértices. Com 0..2 vértices a área é 0 e o perímetro é o comprimento
  /// da linha aberta.
  static AreaMeasurement fromUtm(List<UtmCoordinate> pts) {
    final n = pts.length;
    if (n == 0) return AreaMeasurement.empty;

    double perim = 0;
    for (int i = 0; i < n - 1; i++) {
      perim += _dist(pts[i], pts[i + 1]);
    }

    double area = 0;
    if (n >= 3) {
      perim += _dist(pts[n - 1], pts[0]); // fecha o anel
      for (int i = 0; i < n; i++) {
        final j = (i + 1) % n;
        area += pts[i].easting * pts[j].northing -
            pts[j].easting * pts[i].northing;
      }
      area = area.abs() / 2.0;
    }

    return AreaMeasurement(
      areaSqMeters: area,
      perimeterMeters: perim,
      vertexCount: n,
    );
  }

  /// Conveniência: projeta cada vértice lat/lon -> UTM SIRGAS 2000 e calcula.
  /// `latLon` é uma lista de pares [lat, lon] em graus.
  static AreaMeasurement fromLatLon(List<List<double>> latLon) {
    final pts = latLon
        .map((p) => CoordinateService.toUtmSirgas2000(p[0], p[1]))
        .toList();
    return fromUtm(pts);
  }

  static double _dist(UtmCoordinate a, UtmCoordinate b) {
    final dx = a.easting - b.easting;
    final dy = a.northing - b.northing;
    return math.sqrt(dx * dx + dy * dy);
  }
}
