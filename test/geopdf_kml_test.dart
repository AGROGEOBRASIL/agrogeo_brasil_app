// test/geopdf_kml_test.dart
//
// Testes de importação/exportação de KML do módulo GeoPDF:
//  1. Round-trip: exportar uma medição -> reimportar o KML gerado -> mesmos
//     vértices (1e-9) e mesma área.
//  2. Parse de um KML real (fixture) com namespace e altitude nas coordenadas.
//  3. Erros amigáveis: KML sem polígonos e XML corrompido.
//
// Rodar:  flutter test test/geopdf_kml_test.dart

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:agrogeo_brasil_app_main/modules/geopdf/models/area_measurement_record.dart';
import 'package:agrogeo_brasil_app_main/modules/geopdf/services/area_calculator.dart';
import 'package:agrogeo_brasil_app_main/modules/geopdf/services/kml_service.dart';

void main() {
  group('KML round-trip (exportar -> importar)', () {
    test('preserva vértices (1e-9) e área', () {
      final ring = <List<double>>[
        [-9.100000, -55.200000], // [lat, lon]
        [-9.100000, -55.199000],
        [-9.099000, -55.199000],
        [-9.099000, -55.200000],
      ];
      final m = AreaCalculator.fromLatLon(ring);
      final rec = AreaMeasurementRecord(
        id: '1700000000000',
        name: 'Talhão 3',
        createdAtMillis: 1700000000000,
        verticesLatLon: ring,
        areaSqMeters: m.areaSqMeters,
        perimeterMeters: m.perimeterMeters,
      );

      final kml = KmlService.buildKml([rec]);
      final polys = KmlService.parse(kml);

      expect(polys.length, 1);
      final back = polys.single;
      expect(back.name, 'Talhão 3');
      // Vértice de fechamento removido na importação.
      expect(back.verticesLatLon.length, ring.length);
      for (int i = 0; i < ring.length; i++) {
        expect(back.verticesLatLon[i][0], closeTo(ring[i][0], 1e-9),
            reason: 'lat[$i]');
        expect(back.verticesLatLon[i][1], closeTo(ring[i][1], 1e-9),
            reason: 'lon[$i]');
      }

      // Área recalculada do KML reimportado = área original.
      final back2 = AreaCalculator.fromLatLon(back.verticesLatLon);
      expect(back2.areaSqMeters, closeTo(m.areaSqMeters, 1e-6));
    });

    test('exporta várias medições num só KML', () {
      AreaMeasurementRecord make(String id, String name, double dLon) {
        final ring = <List<double>>[
          [-9.1, -55.2 + dLon],
          [-9.1, -55.199 + dLon],
          [-9.099, -55.199 + dLon],
        ];
        final m = AreaCalculator.fromLatLon(ring);
        return AreaMeasurementRecord(
          id: id,
          name: name,
          createdAtMillis: int.parse(id),
          verticesLatLon: ring,
          areaSqMeters: m.areaSqMeters,
          perimeterMeters: m.perimeterMeters,
        );
      }

      final kml = KmlService.buildKml([
        make('1', 'A', 0.0),
        make('2', 'B', 0.01),
      ]);
      final polys = KmlService.parse(kml);
      expect(polys.length, 2);
      expect(polys.map((p) => p.name), containsAll(<String>['A', 'B']));
    });
  });

  group('Parse de KML real (namespace + altitude)', () {
    test('extrai o polígono ignorando altitude e o Point', () {
      final file = File('test/fixtures/sample_with_namespace_alt.kml');
      expect(file.existsSync(), isTrue,
          reason: 'fixture não encontrada');
      final polys = KmlService.parse(file.readAsStringSync());

      // 1 Polygon + 1 LineString (3+ pontos); o Point é ignorado.
      expect(polys.length, 2);

      final poly = polys.firstWhere((p) => p.name == 'Talhão Norte');
      expect(poly.verticesLatLon.length, 4); // fechamento removido
      // Ordem lon,lat,alt no arquivo -> [lat, lon] sem alt.
      expect(poly.verticesLatLon.first[0], closeTo(-9.100000, 1e-9));
      expect(poly.verticesLatLon.first[1], closeTo(-55.200000, 1e-9));

      // Área plausível e positiva (recalculada pelo nosso calculador).
      final m = AreaCalculator.fromLatLon(poly.verticesLatLon);
      expect(m.areaSqMeters, greaterThan(0));

      final line = polys.firstWhere((p) => p.name == 'Cerca leste');
      expect(line.verticesLatLon.length, 3);
    });
  });

  group('Erros amigáveis', () {
    test('KML sem polígonos retorna lista vazia', () {
      const kml = '<?xml version="1.0"?>'
          '<kml xmlns="http://www.opengis.net/kml/2.2"><Document>'
          '<Placemark><name>Só um ponto</name>'
          '<Point><coordinates>-55.1,-9.1</coordinates></Point>'
          '</Placemark></Document></kml>';
      expect(KmlService.parse(kml), isEmpty);
    });

    test('XML corrompido lança FormatException', () {
      expect(() => KmlService.parse('<<< não é xml >>>'),
          throwsA(isA<FormatException>()));
    });

    test('coordenadas inválidas são ignoradas sem crash', () {
      const kml = '<?xml version="1.0"?>'
          '<kml xmlns="http://www.opengis.net/kml/2.2"><Document>'
          '<Placemark><name>Quebrado</name><Polygon><outerBoundaryIs>'
          '<LinearRing><coordinates>abc,def 1,2,3 xyz</coordinates>'
          '</LinearRing></outerBoundaryIs></Polygon></Placemark>'
          '</Document></kml>';
      // Só 1 par válido (1,2) -> < 3 vértices -> nenhum polígono, sem crash.
      expect(KmlService.parse(kml), isEmpty);
    });
  });
}
