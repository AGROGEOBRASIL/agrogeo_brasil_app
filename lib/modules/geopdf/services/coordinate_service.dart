// lib/modules/geopdf/services/coordinate_service.dart
//
// Conversão de coordenadas para o módulo GeoPDF:
//  - GeoAffine: transformação afim entre o espaço normalizado do VIEWPORT
//    (u,v) e o espaço geográfico (lon, lat), ajustada por mínimos quadrados a
//    partir dos pontos de controle GPTS/LPTS. Suporta mapas rotacionados.
//  - GeoPdfPageMapper: compõe a afim com o /BBox do viewport e o MediaBox da
//    página, convertendo lon/lat <-> fração da PÁGINA inteira — necessário
//    quando o mapa georreferenciado cobre só parte da página (cabeçalho/
//    margens/rodapé, como nos GeoPDFs do painel AGROGEO).
//  - toUtmSirgas2000: projeta WGS84 lat/lon para UTM SIRGAS 2000, detectando a
//    zona automaticamente (proj4dart).
//
// Observação: no Brasil, WGS84 ≈ SIRGAS 2000 (diferença sub-métrica, sem
// parâmetros oficiais de transformação), então a reprojeção é tratada como
// equivalente em datum — adequado para localização/conferência em campo.

import 'package:proj4dart/proj4dart.dart' as proj4;

import '../models/geo_registration.dart';

/// Transformação afim (u,v) normalizado <-> (lon, lat) graus.
///
///   lon = a*u + b*v + c
///   lat = d*u + e*v + f
class GeoAffine {
  final double a, b, c; // coef. de lon
  final double d, e, f; // coef. de lat

  const GeoAffine(this.a, this.b, this.c, this.d, this.e, this.f);

  /// Ajusta a afim por mínimos quadrados a partir do georreferenciamento.
  /// gpts = [lat, lon]; lpts = [u, v].
  factory GeoAffine.fromRegistration(GeoRegistration reg) {
    final n = reg.gpts.length;
    if (n < 3 || n != reg.lpts.length) {
      throw ArgumentError(
          'Pontos de controle insuficientes para a afim (mínimo 3; recebidos $n).');
    }

    // Monta M^T*M (3x3) e M^T*y para lon e lat (mesma matriz de design).
    double sUU = 0, sUV = 0, sU = 0, sVV = 0, sV = 0, sN = n.toDouble();
    double rLonU = 0, rLonV = 0, rLon = 0;
    double rLatU = 0, rLatV = 0, rLat = 0;

    for (int i = 0; i < n; i++) {
      final u = reg.lpts[i][0];
      final v = reg.lpts[i][1];
      final lat = reg.gpts[i][0];
      final lon = reg.gpts[i][1];

      sUU += u * u;
      sUV += u * v;
      sU += u;
      sVV += v * v;
      sV += v;

      rLonU += u * lon;
      rLonV += v * lon;
      rLon += lon;

      rLatU += u * lat;
      rLatV += v * lat;
      rLat += lat;
    }

    final m = <List<double>>[
      [sUU, sUV, sU],
      [sUV, sVV, sV],
      [sU, sV, sN],
    ];
    final inv = _invert3x3(m);
    if (inv == null) {
      throw ArgumentError(
          'Pontos de controle degenerados (matriz não inversível).');
    }

    final lonCoef = _matVec3(inv, [rLonU, rLonV, rLon]);
    final latCoef = _matVec3(inv, [rLatU, rLatV, rLat]);

    return GeoAffine(
      lonCoef[0], lonCoef[1], lonCoef[2],
      latCoef[0], latCoef[1], latCoef[2],
    );
  }

  /// (u, v) normalizado -> [lon, lat] graus.
  List<double> toLonLat(double u, double v) =>
      [a * u + b * v + c, d * u + e * v + f];

  /// [lon, lat] graus -> (u, v) normalizado.
  List<double> toUV(double lon, double lat) {
    final det = a * e - b * d;
    if (det.abs() < 1e-15) {
      throw StateError('Afim não inversível.');
    }
    final dl = lon - c;
    final dm = lat - f;
    final u = (e * dl - b * dm) / det;
    final v = (-d * dl + a * dm) / det;
    return [u, v];
  }

  // --- álgebra 3x3 ---------------------------------------------------------

  static List<List<double>>? _invert3x3(List<List<double>> m) {
    final a = m[0][0], b = m[0][1], c = m[0][2];
    final d = m[1][0], e = m[1][1], f = m[1][2];
    final g = m[2][0], h = m[2][1], i = m[2][2];

    final det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g);
    if (det.abs() < 1e-18) return null;
    final invDet = 1.0 / det;

    return [
      [
        (e * i - f * h) * invDet,
        (c * h - b * i) * invDet,
        (b * f - c * e) * invDet,
      ],
      [
        (f * g - d * i) * invDet,
        (a * i - c * g) * invDet,
        (c * d - a * f) * invDet,
      ],
      [
        (d * h - e * g) * invDet,
        (b * g - a * h) * invDet,
        (a * e - b * d) * invDet,
      ],
    ];
  }

  static List<double> _matVec3(List<List<double>> m, List<double> v) => [
        m[0][0] * v[0] + m[0][1] * v[1] + m[0][2] * v[2],
        m[1][0] * v[0] + m[1][1] * v[1] + m[1][2] * v[2],
        m[2][0] * v[0] + m[2][1] * v[1] + m[2][2] * v[2],
      ];
}

/// Converte lon/lat <-> fração [0..1] da PÁGINA do PDF (origem inf-esquerda),
/// respeitando o /BBox do viewport georreferenciado.
///
/// O LPTS (e portanto a GeoAffine) é normalizado na BBox do VIEWPORT, mas o
/// raster exibido no app cobre a página inteira (MediaBox). Nos GeoPDFs do
/// QGIS viewport == página e as duas frações coincidem; nos GeoPDFs do painel
/// (cabeçalho + margens + rodapé) NÃO coincidem — plotar u,v direto sobre o
/// raster desloca o GPS em até ~10% do mapa. Esta classe faz a ponte correta.
class GeoPdfPageMapper {
  final GeoAffine affine;

  // Página (MediaBox) e viewport (/BBox), em unidades de página (pts).
  final double _pageX0, _pageY0, _pageW, _pageH;
  final double _vpX0, _vpY0, _vpW, _vpH;

  GeoPdfPageMapper._(
    this.affine,
    this._pageX0,
    this._pageY0,
    this._pageW,
    this._pageH,
    this._vpX0,
    this._vpY0,
    this._vpW,
    this._vpH,
  );

  factory GeoPdfPageMapper.fromRegistration(GeoRegistration reg) {
    final affine = GeoAffine.fromRegistration(reg);
    final mb = reg.mediaBox;
    final vp = reg.viewportBBox;
    final pageW = mb[2] - mb[0];
    final pageH = mb[3] - mb[1];
    final vpW = vp[2] - vp[0];
    final vpH = vp[3] - vp[1];
    if (pageW <= 0 || pageH <= 0 || vpW <= 0 || vpH <= 0) {
      throw ArgumentError(
          'MediaBox/BBox degenerados (página $mb, viewport $vp).');
    }
    return GeoPdfPageMapper._(
        affine, mb[0], mb[1], pageW, pageH, vp[0], vp[1], vpW, vpH);
  }

  /// (u,v) normalizado do viewport -> fração [fx, fy] da página inteira.
  List<double> uvToPageFraction(double u, double v) => [
        (_vpX0 + u * _vpW - _pageX0) / _pageW,
        (_vpY0 + v * _vpH - _pageY0) / _pageH,
      ];

  /// Fração [fx, fy] da página inteira -> (u,v) normalizado do viewport.
  List<double> pageFractionToUv(double fx, double fy) => [
        (_pageX0 + fx * _pageW - _vpX0) / _vpW,
        (_pageY0 + fy * _pageH - _vpY0) / _vpH,
      ];

  /// [lon, lat] graus -> (u,v) do viewport (p/ testar se está dentro do mapa).
  List<double> toUV(double lon, double lat) => affine.toUV(lon, lat);

  /// [lon, lat] graus -> fração [fx, fy] da página.
  List<double> lonLatToPageFraction(double lon, double lat) {
    final uv = affine.toUV(lon, lat);
    return uvToPageFraction(uv[0], uv[1]);
  }

  /// Fração [fx, fy] da página -> [lon, lat] graus.
  List<double> pageFractionToLonLat(double fx, double fy) {
    final uv = pageFractionToUv(fx, fy);
    return affine.toLonLat(uv[0], uv[1]);
  }
}

/// Coordenada UTM resultante de uma projeção.
class UtmCoordinate {
  final double easting; // E (m)
  final double northing; // N (m)
  final int zone; // ex.: 21
  final bool isSouth;

  const UtmCoordinate({
    required this.easting,
    required this.northing,
    required this.zone,
    required this.isSouth,
  });

  /// Rótulo da zona, ex.: "21S".
  String get zoneLabel => '$zone${isSouth ? 'S' : 'N'}';

  @override
  String toString() =>
      'UTM $zoneLabel  E ${easting.toStringAsFixed(2)}  '
      'N ${northing.toStringAsFixed(2)}';
}

class CoordinateService {
  CoordinateService._();

  /// Zona UTM para uma longitude em graus.
  static int utmZoneForLon(double lon) {
    final z = ((lon + 180.0) / 6.0).floor() + 1;
    return z.clamp(1, 60);
  }

  /// Projeta WGS84 (lat/lon, graus) para UTM SIRGAS 2000, detectando a zona.
  ///
  /// Usa o elipsoide GRS80 (SIRGAS 2000). A diferença de datum p/ WGS84 no
  /// Brasil é sub-métrica e tratada como equivalente.
  static UtmCoordinate toUtmSirgas2000(double lat, double lon) {
    final zone = utmZoneForLon(lon);
    final south = lat < 0;

    final wgs84 = proj4.Projection.get('EPSG:4326') ??
        proj4.Projection.add(
            'EPSG:4326', '+proj=longlat +datum=WGS84 +no_defs');

    final key = 'AGROGEO:SIRGAS2000_UTM_$zone${south ? 'S' : 'N'}';
    final def = '+proj=utm +zone=$zone ${south ? '+south ' : ''}'
        '+ellps=GRS80 +towgs84=0,0,0,0,0,0,0 +units=m +no_defs';
    final utm = proj4.Projection.get(key) ?? proj4.Projection.add(key, def);

    // proj4dart: para longlat, Point(x: lon, y: lat).
    final p = wgs84.transform(utm, proj4.Point(x: lon, y: lat));

    return UtmCoordinate(
      easting: p.x,
      northing: p.y,
      zone: zone,
      isSouth: south,
    );
  }
}
