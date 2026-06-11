// test/geopdf_area_test.dart
//
// Validação do modo de medição de área (estilo Avenza) do módulo GeoPDF:
//  1. Cálculo de área por Shoelace sobre UTM (quadrado 100x100 m = 1 ha).
//  2. Polígono real com os cantos do modelo_geopdf.pdf (pipeline lat/lon->UTM).
//  3. Round-trip da afim (direta toUV + inversa toLonLat) nos 4 cantos GPTS.
//
// Rodar:  flutter test test/geopdf_area_test.dart

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:agrogeo_brasil_app_main/modules/geopdf/models/geo_registration.dart';
import 'package:agrogeo_brasil_app_main/modules/geopdf/services/area_calculator.dart';
import 'package:agrogeo_brasil_app_main/modules/geopdf/services/coordinate_service.dart';
import 'package:agrogeo_brasil_app_main/modules/geopdf/services/geopdf_geo_parser.dart';

UtmCoordinate _utm(double e, double n) =>
    UtmCoordinate(easting: e, northing: n, zone: 21, isSouth: true);

void main() {
  group('AreaCalculator (Shoelace em UTM)', () {
    test('quadrado de 100 m x 100 m = 10.000 m² = 1,0000 ha', () {
      // Quadrado em UTM (E/N metros), sentido anti-horário.
      final pts = <UtmCoordinate>[
        _utm(500000, 7000000),
        _utm(500100, 7000000),
        _utm(500100, 7000100),
        _utm(500000, 7000100),
      ];
      final m = AreaCalculator.fromUtm(pts);

      expect(m.areaSqMeters, closeTo(10000.0, 1e-6));
      expect(m.hectares, closeTo(1.0, 1e-9));
      expect(m.perimeterMeters, closeTo(400.0, 1e-6));
      expect(m.vertexCount, 4);
    });

    test('orientação horária dá a mesma área (valor absoluto)', () {
      final ccw = AreaCalculator.fromUtm(<UtmCoordinate>[
        _utm(500000, 7000000),
        _utm(500100, 7000000),
        _utm(500100, 7000100),
        _utm(500000, 7000100),
      ]);
      final cw = AreaCalculator.fromUtm(<UtmCoordinate>[
        _utm(500000, 7000000),
        _utm(500000, 7000100),
        _utm(500100, 7000100),
        _utm(500100, 7000000),
      ]);
      expect(cw.areaSqMeters, closeTo(ccw.areaSqMeters, 1e-6));
    });

    test('0..2 vértices: área 0, sem fechamento', () {
      expect(AreaCalculator.fromUtm([]).areaSqMeters, 0);
      expect(AreaCalculator.fromUtm([_utm(0, 0)]).areaSqMeters, 0);
      final two = AreaCalculator.fromUtm([_utm(0, 0), _utm(0, 50)]);
      expect(two.areaSqMeters, 0);
      expect(two.perimeterMeters, closeTo(50, 1e-6)); // linha aberta
    });
  });

  group('Polígono real do modelo_geopdf.pdf', () {
    test('área via lat/lon->UTM bate com a Shoelace manual e é plausível', () {
      final file = File('test/modelo_geopdf.pdf');
      expect(file.existsSync(), isTrue,
          reason: 'test/modelo_geopdf.pdf não encontrado');

      final GeoRegistration reg = GeoPdfGeoParser.parseFile(file);
      expect(reg.gpts.length, greaterThanOrEqualTo(4));

      // Cantos do mapa em [lat, lon] na ordem do anel (NW, NE, SE, SW) para
      // não cruzar as arestas.
      final byCorner = <String, List<double>>{};
      for (int i = 0; i < reg.gpts.length; i++) {
        final u = reg.lpts[i][0], v = reg.lpts[i][1];
        final key = '${v >= 0.5 ? 'N' : 'S'}${u >= 0.5 ? 'E' : 'W'}';
        byCorner[key] = reg.gpts[i]; // [lat, lon]
      }
      final ring = <List<double>>[
        byCorner['NW']!,
        byCorner['NE']!,
        byCorner['SE']!,
        byCorner['SW']!,
      ];

      final m = AreaCalculator.fromLatLon(ring);

      // Shoelace manual sobre as mesmas projeções UTM.
      final utm = ring
          .map((p) => CoordinateService.toUtmSirgas2000(p[0], p[1]))
          .toList();
      double acc = 0;
      for (int i = 0; i < utm.length; i++) {
        final j = (i + 1) % utm.length;
        acc += utm[i].easting * utm[j].northing -
            utm[j].easting * utm[i].northing;
      }
      final manual = acc.abs() / 2.0;

      expect(m.areaSqMeters, closeTo(manual, 1e-3));
      expect(m.vertexCount, 4);
      // Plausibilidade: fazenda local, área positiva e não absurda.
      expect(m.hectares, greaterThan(0.0));
      expect(m.hectares, lessThan(1000000.0));

      // ignore: avoid_print
      print('Polígono modelo: ${m.hectares.toStringAsFixed(4)} ha '
          '(${m.areaSqMeters.toStringAsFixed(2)} m²), '
          'perím ${m.perimeterMeters.toStringAsFixed(2)} m');
    });
  });

  group('Round-trip da afim (direta + inversa)', () {
    test('toUV -> toLonLat nos 4 cantos GPTS volta ao ponto original', () {
      final file = File('test/modelo_geopdf.pdf');
      final reg = GeoPdfGeoParser.parseFile(file);
      final affine = GeoAffine.fromRegistration(reg);

      for (int i = 0; i < reg.gpts.length; i++) {
        final lat = reg.gpts[i][0];
        final lon = reg.gpts[i][1];

        // Direta: lon/lat -> uv. Inversa: uv -> lon/lat.
        final uv = affine.toUV(lon, lat);
        final back = affine.toLonLat(uv[0], uv[1]); // [lon, lat]

        expect(back[0], closeTo(lon, 1e-6), reason: 'lon do canto $i');
        expect(back[1], closeTo(lat, 1e-6), reason: 'lat do canto $i');
      }
    });
  });
}
