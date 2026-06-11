// test/geopdf_corners_test.dart
//
// Validação da Etapa 1 do módulo GeoPDF.
//
// Lê o GeoPDF real (test/modelo_geopdf.pdf), extrai o georreferenciamento
// ISO32000, ajusta a afim e imprime os cantos do mapa em UTM SIRGAS 2000 para
// conferência manual com os valores do QGIS.
//
// Rodar:  flutter test test/geopdf_corners_test.dart
// (a saída detalhada aparece com:  flutter test --reporter expanded ... )

// ignore_for_file: avoid_print  -- este teste imprime os cantos para conferência manual.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:agrogeo_brasil_app_main/modules/geopdf/models/geo_registration.dart';
import 'package:agrogeo_brasil_app_main/modules/geopdf/services/geopdf_geo_parser.dart';
import 'package:agrogeo_brasil_app_main/modules/geopdf/services/coordinate_service.dart';

void main() {
  test('extrai georreferenciamento e imprime cantos em UTM SIRGAS 2000', () {
    final file = File('test/modelo_geopdf.pdf');
    expect(file.existsSync(), isTrue,
        reason: 'test/modelo_geopdf.pdf não encontrado');

    final GeoRegistration reg = GeoPdfGeoParser.parseFile(file);

    print('\n========== GEORREFERENCIAMENTO EXTRAÍDO ==========');
    print('EPSG (GCS): ${reg.epsg}');
    print('MediaBox:     ${reg.mediaBox}');
    print('Viewport BBox:${reg.viewportBBox}');
    print('Pontos de controle: ${reg.gpts.length}');
    print('WKT: ${reg.wkt}');

    expect(reg.isValid, isTrue, reason: 'georreferenciamento inválido');
    expect(reg.gpts.length, greaterThanOrEqualTo(4));

    final affine = GeoAffine.fromRegistration(reg);

    // ---- Pontos de controle (GPTS) em lat/lon e UTM ----
    print('\n---------- PONTOS DE CONTROLE (GPTS) ----------');
    for (int i = 0; i < reg.gpts.length; i++) {
      final lat = reg.gpts[i][0];
      final lon = reg.gpts[i][1];
      final utm = CoordinateService.toUtmSirgas2000(lat, lon);
      print('GCP $i: lat ${lat.toStringAsFixed(8)}  '
          'lon ${lon.toStringAsFixed(8)}  ->  $utm');
    }

    // ---- Cantos da página (afim avaliada em (u,v) das extremidades) ----
    // u,v normalizados: (0,0)=inf-esq, (1,0)=inf-dir, (1,1)=sup-dir, (0,1)=sup-esq.
    final corners = <String, List<double>>{
      'Inferior-Esquerdo (SW)': [0, 0],
      'Inferior-Direito  (SE)': [1, 0],
      'Superior-Direito  (NE)': [1, 1],
      'Superior-Esquerdo (NW)': [0, 1],
    };

    print('\n---------- CANTOS DO MAPA (afim -> UTM SIRGAS 2000) ----------');
    double minE = double.infinity, minN = double.infinity;
    double maxE = -double.infinity, maxN = -double.infinity;
    int? zone;
    bool? south;

    corners.forEach((label, uv) {
      final lonLat = affine.toLonLat(uv[0], uv[1]);
      final lon = lonLat[0];
      final lat = lonLat[1];
      final utm = CoordinateService.toUtmSirgas2000(lat, lon);
      zone = utm.zone;
      south = utm.isSouth;
      minE = utm.easting < minE ? utm.easting : minE;
      maxE = utm.easting > maxE ? utm.easting : maxE;
      minN = utm.northing < minN ? utm.northing : minN;
      maxN = utm.northing > maxN ? utm.northing : maxN;
      print('$label: lat ${lat.toStringAsFixed(8)}  '
          'lon ${lon.toStringAsFixed(8)}');
      print('    -> $utm');
    });

    print('\n---------- EXTENT UTM (zona $zone${south! ? 'S' : 'N'}) ----------');
    print('E:  ${minE.toStringAsFixed(2)}  ..  ${maxE.toStringAsFixed(2)}'
        '   (largura ${(maxE - minE).toStringAsFixed(2)} m)');
    print('N:  ${minN.toStringAsFixed(2)}  ..  ${maxN.toStringAsFixed(2)}'
        '   (altura  ${(maxN - minN).toStringAsFixed(2)} m)');
    print('==================================================\n');

    // ---- Sanidade ----
    expect(reg.epsg, 4326, reason: 'GCS esperado WGS84 (EPSG:4326)');
    expect(zone, 21, reason: 'zona UTM esperada 21');
    expect(south, isTrue, reason: 'hemisfério esperado Sul');
    // Eastings/Northings dentro de faixas plausíveis de UTM no Brasil.
    expect(minE, greaterThan(160000));
    expect(maxE, lessThan(834000));
    expect(minN, greaterThan(0));
    expect(maxN, lessThan(10000000));

    // Ida-e-volta da afim: um ponto de controle deve voltar ao seu (u,v).
    final uvBack = affine.toUV(reg.gpts[0][1], reg.gpts[0][0]);
    expect(uvBack[0], closeTo(reg.lpts[0][0], 1e-6));
    expect(uvBack[1], closeTo(reg.lpts[0][1], 1e-6));
  });
}
