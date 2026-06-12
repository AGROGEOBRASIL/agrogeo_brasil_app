// lib/modules/geopdf/services/kml_service.dart
//
// Importação/exportação de KML 2.2 para as medições do módulo GeoPDF.
//
// Os vértices das medições já são lat/lon WGS84 (EPSG:4326) — datum nativo do
// KML — então NÃO há reprojeção. Atenção à ordem do KML: <coordinates> usa
// "lon,lat[,alt]" (LONGITUDE primeiro), tokens separados por espaço/quebra de
// linha. O LinearRing exige o anel FECHADO (primeiro vértice repetido no fim);
// na exportação fechamos o anel, na importação removemos a duplicata.
//
// Esta classe é PURA (string in/out) para ser testável em VM. A escolha de
// arquivo, escrita em disco e compartilhamento ficam na tela.

import 'package:xml/xml.dart';

import '../models/area_measurement_record.dart';

/// Geometria de polígono extraída de um KML: nome (se houver) e vértices em
/// lat/lon (graus), já SEM o vértice de fechamento do LinearRing.
class KmlPolygon {
  final String? name;
  final List<List<double>> verticesLatLon; // [[lat, lon], ...]

  const KmlPolygon({this.name, required this.verticesLatLon});
}

class KmlService {
  KmlService._();

  static const String _ns = 'http://www.opengis.net/kml/2.2';

  // Cores no formato KML "aabbggrr". Verde AGROGEO (0xFF388E3C: R=38 G=8E B=3C).
  static const String _lineColorKml = 'ff3c8e38'; // linha opaca
  static const String _polyColorKml = '593c8e38'; // preenchimento ~35%

  // --- Exportação ----------------------------------------------------------

  /// Gera um KML 2.2 com um `<Placemark>`/`<Polygon>` por medição.
  static String buildKml(
    List<AreaMeasurementRecord> recs, {
    String documentName = 'Medições AGROGEO',
  }) {
    final b = XmlBuilder();
    b.processing('xml', 'version="1.0" encoding="UTF-8"');
    b.element('kml', nest: () {
      b.attribute('xmlns', _ns);
      b.element('Document', nest: () {
        b.element('name', nest: documentName);
        b.element('Style', nest: () {
          b.attribute('id', 'agrogeo');
          b.element('LineStyle', nest: () {
            b.element('color', nest: _lineColorKml);
            b.element('width', nest: '2');
          });
          b.element('PolyStyle', nest: () {
            b.element('color', nest: _polyColorKml);
          });
        });
        for (final rec in recs) {
          _buildPlacemark(b, rec);
        }
      });
    });
    return b.buildDocument().toXmlString(pretty: true, indent: '  ');
  }

  static void _buildPlacemark(XmlBuilder b, AreaMeasurementRecord rec) {
    b.element('Placemark', nest: () {
      b.element('name', nest: rec.name);
      b.element('description', nest: _describe(rec));
      b.element('styleUrl', nest: '#agrogeo');
      b.element('Polygon', nest: () {
        b.element('tessellate', nest: '1');
        b.element('outerBoundaryIs', nest: () {
          b.element('LinearRing', nest: () {
            b.element('coordinates', nest: _coordsForRing(rec.verticesLatLon));
          });
        });
      });
    });
  }

  static String _describe(AreaMeasurementRecord rec) {
    final ha = rec.hectares.toStringAsFixed(4);
    final m2 = rec.areaSqMeters.toStringAsFixed(2);
    final perim = rec.perimeterMeters.toStringAsFixed(1);
    return 'Área: $ha ha ($m2 m²)\nPerímetro: $perim m\n'
        'Vértices: ${rec.verticesLatLon.length}';
  }

  /// "lon,lat,0" por vértice (longitude primeiro), com o anel FECHADO
  /// (primeiro vértice repetido no fim). Usa toString() dos doubles, que no
  /// Dart é a menor representação que volta EXATAMENTE ao mesmo valor — então
  /// o round-trip preserva os vértices.
  static String _coordsForRing(List<List<double>> verts) {
    if (verts.isEmpty) return '';
    final ring = <List<double>>[...verts, verts.first];
    return ring.map((p) => '${p[1]},${p[0]},0').join('\n            ');
  }

  // --- Importação ----------------------------------------------------------

  /// Faz o parse de um KML e devolve os polígonos encontrados. Lança
  /// [FormatException] se o XML for inválido. Tolera namespaces, prefixos,
  /// espaços e altitude opcional nas coordenadas.
  static List<KmlPolygon> parse(String kml) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(kml);
    } catch (e) {
      throw const FormatException('Arquivo KML inválido ou corrompido.');
    }

    final out = <KmlPolygon>[];
    int idx = 0;
    for (final pm in _allLocal(doc, 'Placemark')) {
      idx++;
      final name = _firstLocalText(pm, 'name');

      // Polígonos (foco). Pega só o anel externo (outerBoundaryIs), ignorando
      // buracos (innerBoundaryIs).
      var foundPolygon = false;
      for (final poly in _allLocal(pm, 'Polygon')) {
        final outer = _firstLocal(poly, 'outerBoundaryIs');
        final coordsEl = _firstLocal(outer ?? poly, 'coordinates');
        if (coordsEl == null) continue;
        final ring = _stripClosing(_parseCoords(coordsEl.innerText));
        if (ring.length >= 3) {
          out.add(KmlPolygon(
              name: name ?? 'Importado $idx', verticesLatLon: ring));
          foundPolygon = true;
        }
      }
      if (foundPolygon) continue;

      // Sem polígono: aceita LineString fechável (3+ pontos) como anel.
      for (final ls in _allLocal(pm, 'LineString')) {
        final coordsEl = _firstLocal(ls, 'coordinates');
        if (coordsEl == null) continue;
        final ring = _stripClosing(_parseCoords(coordsEl.innerText));
        if (ring.length >= 3) {
          out.add(KmlPolygon(
              name: name ?? 'Importado $idx', verticesLatLon: ring));
        }
      }
      // <Point> é ignorado: um único ponto não define uma área.
    }
    return out;
  }

  /// Tokens "lon,lat[,alt]" -> lista de [lat, lon]. Ignora tokens inválidos.
  static List<List<double>> _parseCoords(String raw) {
    final out = <List<double>>[];
    for (final tok in raw.trim().split(RegExp(r'\s+'))) {
      if (tok.isEmpty) continue;
      final parts = tok.split(',');
      if (parts.length < 2) continue;
      final lon = double.tryParse(parts[0].trim());
      final lat = double.tryParse(parts[1].trim());
      if (lon == null || lat == null) continue;
      out.add([lat, lon]);
    }
    return out;
  }

  /// Remove o vértice de fechamento (primeiro == último) do anel, se houver.
  static List<List<double>> _stripClosing(List<List<double>> v) {
    if (v.length >= 2) {
      final a = v.first, b = v.last;
      if ((a[0] - b[0]).abs() < 1e-12 && (a[1] - b[1]).abs() < 1e-12) {
        return v.sublist(0, v.length - 1);
      }
    }
    return v;
  }

  // --- helpers de XML tolerantes a namespace -------------------------------

  static Iterable<XmlElement> _allLocal(XmlNode node, String local) =>
      node.descendants
          .whereType<XmlElement>()
          .where((e) => e.name.local == local);

  static XmlElement? _firstLocal(XmlNode node, String local) {
    for (final e in node.descendants.whereType<XmlElement>()) {
      if (e.name.local == local) return e;
    }
    return null;
  }

  static String? _firstLocalText(XmlNode node, String local) {
    final e = _firstLocal(node, local);
    final t = e?.innerText.trim();
    return (t == null || t.isEmpty) ? null : t;
  }
}
