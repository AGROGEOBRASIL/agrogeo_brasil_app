// lib/modules/geopdf/models/area_measurement_record.dart
//
// Uma medição de área salva pelo usuário, vinculada a um GeoPDF.
//
// Os VÉRTICES em lat/lon (graus) são a FONTE DA VERDADE — área e perímetro são
// gravados junto apenas como cache para exibição rápida na lista (podem ser
// recalculados dos vértices via AreaCalculator). Persistido por mapa em
// `measurements_<mapId>.json` (ver MeasurementStore).

class AreaMeasurementRecord {
  /// Identificador único (timestamp de criação, em millis, como String).
  final String id;

  /// Nome dado pelo usuário (ex.: "Talhão 3").
  final String name;

  /// Criação (millis desde epoch).
  final int createdAtMillis;

  /// Vértices do polígono, cada um [lat, lon] em graus. Fonte da verdade.
  final List<List<double>> verticesLatLon;

  /// Área (m²) — cache; hectares = m²/10.000.
  final double areaSqMeters;

  /// Perímetro (m) — cache.
  final double perimeterMeters;

  /// Visível no mapa (toggle de exibição, persistido).
  final bool visible;

  const AreaMeasurementRecord({
    required this.id,
    required this.name,
    required this.createdAtMillis,
    required this.verticesLatLon,
    required this.areaSqMeters,
    required this.perimeterMeters,
    this.visible = true,
  });

  double get hectares => areaSqMeters / 10000.0;

  DateTime get createdAt => DateTime.fromMillisecondsSinceEpoch(createdAtMillis);

  AreaMeasurementRecord copyWith({String? name, bool? visible}) =>
      AreaMeasurementRecord(
        id: id,
        name: name ?? this.name,
        createdAtMillis: createdAtMillis,
        verticesLatLon: verticesLatLon,
        areaSqMeters: areaSqMeters,
        perimeterMeters: perimeterMeters,
        visible: visible ?? this.visible,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'createdAtMillis': createdAtMillis,
        'vertices': verticesLatLon
            .map((p) => {'lat': p[0], 'lon': p[1]})
            .toList(),
        'areaSqMeters': areaSqMeters,
        'perimeterMeters': perimeterMeters,
        'visible': visible,
      };

  factory AreaMeasurementRecord.fromJson(Map<String, dynamic> json) {
    final verts = (json['vertices'] as List)
        .map((e) => <double>[
              (e['lat'] as num).toDouble(),
              (e['lon'] as num).toDouble(),
            ])
        .toList();
    return AreaMeasurementRecord(
      id: json['id'] as String,
      name: json['name'] as String,
      createdAtMillis: (json['createdAtMillis'] as num).toInt(),
      verticesLatLon: verts,
      areaSqMeters: (json['areaSqMeters'] as num).toDouble(),
      perimeterMeters: (json['perimeterMeters'] as num).toDouble(),
      visible: json['visible'] as bool? ?? true,
    );
  }
}
