// lib/modules/geopdf/models/geo_registration.dart
//
// Georreferenciamento extraído de um GeoPDF (encoding ISO 32000 / OGC).
// Dados brutos lidos do dicionário /VP -> /Measure(/GEO): GPTS (pontos
// geográficos), LPTS (pontos normalizados na BBox do viewport), BBox do
// viewport, MediaBox da página e o GCS (sistema de coordenadas geográfico).
//
// Convenções:
//  - gpts: cada item é [lat, lon] em graus (ordem do GCS p/ EPSG:4326).
//  - lpts: cada item é [u, v], frações em [0..1] relativas à BBox do viewport,
//          com origem no canto inferior-esquerdo (espaço PDF, y para cima).
//  - viewportBBox / mediaBox: [x0, y0, x1, y1] em unidades de página (pts).

class GeoRegistration {
  /// Pontos geográficos de controle, cada um [lat, lon] em graus.
  final List<List<double>> gpts;

  /// Pontos normalizados [u, v] em [0..1] na BBox do viewport, correspondendo
  /// índice a índice com [gpts].
  final List<List<double>> lpts;

  /// BBox do viewport em unidades de página [x0, y0, x1, y1].
  final List<double> viewportBBox;

  /// MediaBox da página em unidades de página [x0, y0, x1, y1].
  final List<double> mediaBox;

  /// Código EPSG do GCS (ex.: 4326 para WGS84 geográfico).
  final int? epsg;

  /// WKT do GCS, quando presente.
  final String? wkt;

  const GeoRegistration({
    required this.gpts,
    required this.lpts,
    required this.viewportBBox,
    required this.mediaBox,
    this.epsg,
    this.wkt,
  });

  /// Largura/altura da BBox do viewport em unidades de página.
  double get bboxWidth => viewportBBox[2] - viewportBBox[0];
  double get bboxHeight => viewportBBox[3] - viewportBBox[1];

  /// Validação mínima: a transformação afim (mínimos quadrados) precisa de
  /// pelo menos 3 pontos de controle não colineares — o QGIS grava 4. Com só
  /// 2 a matriz normal é singular e o mapa falharia ao abrir, mesmo o arquivo
  /// aparecendo como "georreferenciado".
  bool get isValid =>
      gpts.length >= 3 && gpts.length == lpts.length;

  @override
  String toString() =>
      'GeoRegistration(epsg: $epsg, gpts: ${gpts.length}, '
      'viewportBBox: $viewportBBox, mediaBox: $mediaBox)';
}
