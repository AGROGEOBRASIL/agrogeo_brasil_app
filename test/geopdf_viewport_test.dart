// test/geopdf_viewport_test.dart
//
// Regressão do bug de precisão em campo: o app assumia que o viewport
// georreferenciado cobria a PÁGINA inteira do PDF. Isso é verdade nos GeoPDFs
// do QGIS (BBox == MediaBox), mas NÃO nos "Mapas de Campo" do painel AGROGEO,
// que têm cabeçalho, margens e rodapé ao redor da imagem do mapa — o GPS saía
// deslocado em até ~10% do mapa nas bordas e as áreas medidas inflavam ~32%.
//
// Valida o GeoPdfPageMapper com um PDF sintético no MESMO layout do gerador
// do painel (consulta-ferramentas.js, A4 retrato modo "perímetro"):
//   página 595.28 x 841.89, /BBox do viewport [28, 74, 567.28, 777.89].
//
// Rodar:  flutter test test/geopdf_viewport_test.dart

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:agrogeo_brasil_app_main/modules/geopdf/models/geo_registration.dart';
import 'package:agrogeo_brasil_app_main/modules/geopdf/services/coordinate_service.dart';
import 'package:agrogeo_brasil_app_main/modules/geopdf/services/geopdf_geo_parser.dart';

// Extensão geográfica do mapa de teste (sudoeste do Pará).
const _sul = -6.5, _norte = -6.3, _oeste = -55.5, _leste = -55.3;

// Layout do painel: A4 retrato, MG=28, cabeçalho 64, rodapé 46 (sem legenda).
const _pageW = 595.28, _pageH = 841.89;
const _vpX0 = 28.0, _vpY0 = 74.0, _vpX1 = 567.28, _vpY1 = 777.89;

/// PDF sintético (só os dicionários que o parser lê, em texto plano) no mesmo
/// formato que o gerador do painel grava: /Measure e /GCS como referências
/// indiretas, /BBox no mesmo << >> do /Type /Viewport, GPTS = SW, NW, NE, SE.
Uint8List _pdfSintetico({required List<double> bbox}) {
  final conteudo = '''
%PDF-1.7
1 0 obj
<< /Type /Page /MediaBox [ 0 0 $_pageW $_pageH ] /VP [ 2 0 R ] >>
endobj
2 0 obj
<< /Type /Viewport /BBox [ ${bbox.join(' ')} ] /Measure 3 0 R >>
endobj
3 0 obj
<< /Type /Measure /Subtype /GEO /Bounds [ 0 0 0 1 1 1 1 0 ] /GPTS [ $_sul $_oeste $_norte $_oeste $_norte $_leste $_sul $_leste ] /LPTS [ 0 0 0 1 1 1 1 0 ] /GCS 4 0 R >>
endobj
4 0 obj
<< /Type /GEOGCS /EPSG 4326 >>
endobj
%%EOF
''';
  return Uint8List.fromList(latin1.encode(conteudo));
}

void main() {
  group('Parser: viewport que cobre só parte da página', () {
    test('lê /BBox do viewport e /MediaBox separadamente', () {
      final reg = GeoPdfGeoParser.parseBytes(
          _pdfSintetico(bbox: [_vpX0, _vpY0, _vpX1, _vpY1]));

      expect(reg.viewportBBox, [_vpX0, _vpY0, _vpX1, _vpY1]);
      expect(reg.mediaBox, [0, 0, _pageW, _pageH]);
      expect(reg.epsg, 4326);
      expect(reg.gpts.length, 4);
      expect(reg.isValid, isTrue);
    });
  });

  group('GeoPdfPageMapper: layout do painel (viewport != página)', () {
    late GeoRegistration reg;
    late GeoPdfPageMapper mapper;

    setUp(() {
      reg = GeoPdfGeoParser.parseBytes(
          _pdfSintetico(bbox: [_vpX0, _vpY0, _vpX1, _vpY1]));
      mapper = GeoPdfPageMapper.fromRegistration(reg);
    });

    test('canto SW do mapa cai na fração da página do canto do /BBox', () {
      final f = mapper.lonLatToPageFraction(_oeste, _sul);
      expect(f[0], closeTo(_vpX0 / _pageW, 1e-9)); // e não 0.0
      expect(f[1], closeTo(_vpY0 / _pageH, 1e-9)); // e não 0.0
    });

    test('canto NE do mapa cai na fração da página do canto do /BBox', () {
      final f = mapper.lonLatToPageFraction(_leste, _norte);
      expect(f[0], closeTo(_vpX1 / _pageW, 1e-9)); // e não 1.0
      expect(f[1], closeTo(_vpY1 / _pageH, 1e-9)); // e não 1.0
    });

    test('centro geográfico cai no centro do RETÂNGULO do mapa', () {
      final f = mapper.lonLatToPageFraction(
          (_oeste + _leste) / 2, (_sul + _norte) / 2);
      expect(f[0], closeTo((_vpX0 + _vpX1) / 2 / _pageW, 1e-9));
      expect(f[1], closeTo((_vpY0 + _vpY1) / 2 / _pageH, 1e-9));
    });

    test('round-trip fração da página -> lon/lat -> fração da página', () {
      for (final fx in [0.1, 0.35, 0.5, 0.8]) {
        for (final fy in [0.15, 0.5, 0.9]) {
          final lonLat = mapper.pageFractionToLonLat(fx, fy);
          final back = mapper.lonLatToPageFraction(lonLat[0], lonLat[1]);
          expect(back[0], closeTo(fx, 1e-9));
          expect(back[1], closeTo(fy, 1e-9));
        }
      }
    });

    test('erro que o pipeline antigo cometia é real (sanidade do cenário)', () {
      // Pipeline antigo: fração da página = (u,v) direto. No canto SW a
      // diferença vertical é 74/841.89 ≈ 8.8% da página (~10.5% do mapa).
      final f = mapper.lonLatToPageFraction(_oeste, _sul);
      expect((f[1] - 0.0).abs(), greaterThan(0.08));
    });
  });

  group('GeoPdfPageMapper: viewport == página (caso QGIS) segue exato', () {
    test('uv e fração da página coincidem', () {
      final reg = GeoPdfGeoParser.parseBytes(
          _pdfSintetico(bbox: [0, 0, _pageW, _pageH]));
      final mapper = GeoPdfPageMapper.fromRegistration(reg);

      for (final u in [0.0, 0.25, 0.7, 1.0]) {
        for (final v in [0.0, 0.4, 1.0]) {
          final f = mapper.uvToPageFraction(u, v);
          expect(f[0], closeTo(u, 1e-9));
          expect(f[1], closeTo(v, 1e-9));
        }
      }

      // E bate com a afim pura, como o app fazia antes para o QGIS.
      final affine = GeoAffine.fromRegistration(reg);
      final uv = affine.toUV(_oeste, _sul);
      final f = mapper.lonLatToPageFraction(_oeste, _sul);
      expect(f[0], closeTo(uv[0], 1e-9));
      expect(f[1], closeTo(uv[1], 1e-9));
    });
  });
}
