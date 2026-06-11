// test/geopdf_corners_test.dart
//
// Validação da Etapa 1 do módulo GeoPDF.
//
// Lê o GeoPDF real (test/modelo_geopdf.pdf), extrai o georreferenciamento
// ISO32000 e imprime os cantos do mapa em UTM SIRGAS 2000 para conferência
// manual com o QGIS / pyproj.
//
// A tabela de cantos usa os PONTOS DE CONTROLE (GPTS = neatline = cantos
// georreferenciados reais), convertidos pelo MESMO pipeline de ponto que a
// tela do mapa (Etapa 4) vai usar: lat/lon -> CoordinateService.toUtmSirgas2000.
// (Não usa a extrapolação da afim aos cantos da página, que introduziria um
// pequeno offset onde os LPTS estão recuados da borda.)
//
// Rodar:  flutter test test/geopdf_corners_test.dart --reporter expanded

// ignore_for_file: avoid_print  -- este teste imprime os cantos para conferência manual.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:agrogeo_brasil_app_main/modules/geopdf/models/geo_registration.dart';
import 'package:agrogeo_brasil_app_main/modules/geopdf/services/geopdf_geo_parser.dart';
import 'package:agrogeo_brasil_app_main/modules/geopdf/services/coordinate_service.dart';

/// Rótulo do canto (NW/NE/SW/SE) a partir do LPTS (u,v) normalizado.
String _cornerLabel(double u, double v) {
  final ns = v >= 0.5 ? 'N' : 'S';
  final ew = u >= 0.5 ? 'E' : 'W';
  return '$ns$ew';
}

void main() {
  test('extrai georreferenciamento e imprime cantos em UTM SIRGAS 2000', () {
    final file = File('test/modelo_geopdf.pdf');
    expect(file.existsSync(), isTrue,
        reason: 'test/modelo_geopdf.pdf não encontrado');

    final GeoRegistration reg = GeoPdfGeoParser.parseFile(file);

    print('\n========== GEORREFERENCIAMENTO EXTRAÍDO ==========');
    print('EPSG (GCS): ${reg.epsg}');
    print('MediaBox:      ${reg.mediaBox}');
    print('Viewport BBox: ${reg.viewportBBox}');
    print('Pontos de controle: ${reg.gpts.length}');
    print('WKT: ${reg.wkt}');

    expect(reg.isValid, isTrue, reason: 'georreferenciamento inválido');
    expect(reg.gpts.length, greaterThanOrEqualTo(4));

    // ---- Cantos do mapa = GPTS (pipeline de ponto: lat/lon -> UTM) ----
    print('\n---------- CANTOS DO MAPA (GPTS -> UTM SIRGAS 2000) ----------');
    final corner = <String, UtmCoordinate>{};
    double minE = double.infinity, minN = double.infinity;
    double maxE = -double.infinity, maxN = -double.infinity;
    int? zone;
    bool? south;

    for (int i = 0; i < reg.gpts.length; i++) {
      final lat = reg.gpts[i][0];
      final lon = reg.gpts[i][1];
      final label = _cornerLabel(reg.lpts[i][0], reg.lpts[i][1]);
      final utm = CoordinateService.toUtmSirgas2000(lat, lon);
      corner[label] = utm;

      zone = utm.zone;
      south = utm.isSouth;
      minE = utm.easting < minE ? utm.easting : minE;
      maxE = utm.easting > maxE ? utm.easting : maxE;
      minN = utm.northing < minN ? utm.northing : minN;
      maxN = utm.northing > maxN ? utm.northing : maxN;

      print('$label  lat ${lat.toStringAsFixed(8)}  lon ${lon.toStringAsFixed(8)}'
          '  ->  E ${utm.easting.toStringAsFixed(2)}  '
          'N ${utm.northing.toStringAsFixed(2)}  (zona ${utm.zoneLabel})');
    }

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
    expect(minE, greaterThan(160000));
    expect(maxE, lessThan(834000));
    expect(minN, greaterThan(0));
    expect(maxN, lessThan(10000000));

    // Os 4 cantos foram identificados.
    expect(corner.keys, containsAll(<String>['NW', 'NE', 'SW', 'SE']));

    // Convergência meridiana: dois pontos na MESMA latitude NÃO têm o mesmo N
    // em UTM. Trava o erro reportado (N do NE havia sido confundido com o do NW).
    expect(corner['NE']!.northing, isNot(closeTo(corner['NW']!.northing, 1.0)),
        reason: 'NE.N deve diferir de NW.N (convergência meridiana)');
    expect(corner['SE']!.northing, isNot(closeTo(corner['SW']!.northing, 1.0)),
        reason: 'SE.N deve diferir de SW.N (convergência meridiana)');

    // Coerência geográfica: cantos norte têm N maior que os do sul; cantos
    // leste têm E maior que os do oeste.
    expect(corner['NW']!.northing, greaterThan(corner['SW']!.northing));
    expect(corner['NE']!.northing, greaterThan(corner['SE']!.northing));
    expect(corner['NE']!.easting, greaterThan(corner['NW']!.easting));
    expect(corner['SE']!.easting, greaterThan(corner['SW']!.easting));

    // Ida-e-volta da afim: um ponto de controle deve voltar ao seu (u,v).
    final affine = GeoAffine.fromRegistration(reg);
    final uvBack = affine.toUV(reg.gpts[0][1], reg.gpts[0][0]);
    expect(uvBack[0], closeTo(reg.lpts[0][0], 1e-6));
    expect(uvBack[1], closeTo(reg.lpts[0][1], 1e-6));
  });
}
