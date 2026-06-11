// lib/modules/geopdf/services/geopdf_geo_parser.dart
//
// Parser do georreferenciamento embutido em GeoPDF (ISO 32000 geospatial /
// OGC best practice). Lê os dicionários /VP -> /Measure(/GEO) com /GPTS, /LPTS,
// /Bounds e /GCS.
//
// Os GeoPDFs gerados pelo QGIS/GDAL gravam esses dicionários em TEXTO PLANO
// (não comprimidos), então a extração por varredura é confiável. Quando a
// extração embutida falha, a camada de import deve recorrer ao sidecar JSON.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../models/geo_registration.dart';

class GeoPdfParseException implements Exception {
  final String message;
  GeoPdfParseException(this.message);
  @override
  String toString() => 'GeoPdfParseException: $message';
}

class GeoPdfGeoParser {
  /// Lê o georreferenciamento de um arquivo GeoPDF.
  static GeoRegistration parseFile(File file) =>
      parseBytes(file.readAsBytesSync());

  /// Lê o georreferenciamento a partir dos bytes do PDF.
  ///
  /// Decodifica em latin1 (byte a byte) — seguro para o conteúdo binário do
  /// PDF, e os dicionários geo de interesse são ASCII.
  static GeoRegistration parseBytes(Uint8List bytes) {
    final content = latin1.decode(bytes, allowInvalid: true);

    // /GPTS e /LPTS ficam no dicionário /Measure /Subtype /GEO.
    final gptsFlat = _readNumberArray(content, 'GPTS');
    final lptsFlat = _readNumberArray(content, 'LPTS');

    if (gptsFlat == null || lptsFlat == null) {
      throw GeoPdfParseException(
          'GeoPDF sem georreferenciamento ISO32000 (/GPTS ou /LPTS ausentes).');
    }
    if (gptsFlat.length < 4 || gptsFlat.length.isOdd) {
      throw GeoPdfParseException('/GPTS inválido (${gptsFlat.length} valores).');
    }
    if (lptsFlat.length != gptsFlat.length) {
      throw GeoPdfParseException(
          '/GPTS (${gptsFlat.length}) e /LPTS (${lptsFlat.length}) com '
          'tamanhos diferentes.');
    }

    final gpts = _pairs(gptsFlat); // [lat, lon]
    final lpts = _pairs(lptsFlat); // [u, v]

    // BBox do viewport (dicionário com /Type /Viewport). Cai para o MediaBox
    // se não encontrar.
    final mediaBox = _readNamedBox(content, 'MediaBox');
    final viewportBBox = _readViewportBBox(content) ?? mediaBox;

    if (viewportBBox == null) {
      throw GeoPdfParseException(
          'Não foi possível determinar a BBox da página (/MediaBox /BBox).');
    }

    final epsg = _readInt(content, 'EPSG');
    final wkt = _readWkt(content);

    return GeoRegistration(
      gpts: gpts,
      lpts: lpts,
      viewportBBox: viewportBBox,
      mediaBox: mediaBox ?? viewportBBox,
      epsg: epsg,
      wkt: wkt,
    );
  }

  // --- helpers de extração -------------------------------------------------

  static final _num = r'[-+]?[0-9]*\.?[0-9]+(?:[eE][-+]?[0-9]+)?';

  /// Lê um array de números `/KEY [ ... ]`.
  static List<double>? _readNumberArray(String content, String key) {
    final m = RegExp('/$key\\s*\\[([^\\]]*)\\]').firstMatch(content);
    if (m == null) return null;
    return _parseNumbers(m.group(1)!);
  }

  /// Lê `/KEY [ x0 y0 x1 y1 ]` retornando exatamente 4 números.
  static List<double>? _readNamedBox(String content, String key) {
    final nums = _readNumberArray(content, key);
    if (nums == null || nums.length < 4) return null;
    return nums.sublist(0, 4);
  }

  /// Extrai a /BBox do dicionário que contém `/Type /Viewport`, varrendo o
  /// `<< ... >>` que envolve a palavra-chave (sem dicionários aninhados nesse
  /// objeto na prática do QGIS).
  static List<double>? _readViewportBBox(String content) {
    final vp = RegExp(r'/Type\s*/Viewport').firstMatch(content) ??
        RegExp(r'/Viewport').firstMatch(content);
    if (vp == null) return null;
    final dict = _enclosingDict(content, vp.start);
    if (dict == null) return null;
    final nums = _readNamedBox(dict, 'BBox');
    return nums;
  }

  /// Retorna o conteúdo do `<< ... >>` que envolve [index], casando `<<`/`>>`
  /// com contagem de profundidade.
  static String? _enclosingDict(String content, int index) {
    // Recua até o `<<` de abertura correspondente.
    int depth = 0;
    int start = -1;
    for (int i = index; i >= 1; i--) {
      if (content[i - 1] == '<' && content[i] == '<') {
        if (depth == 0) {
          start = i - 1;
          break;
        }
        depth--;
        i--;
      } else if (content[i - 1] == '>' && content[i] == '>') {
        depth++;
        i--;
      }
    }
    if (start < 0) return null;

    // Avança até o `>>` de fechamento correspondente.
    depth = 0;
    for (int i = start; i < content.length - 1; i++) {
      if (content[i] == '<' && content[i + 1] == '<') {
        depth++;
        i++;
      } else if (content[i] == '>' && content[i + 1] == '>') {
        depth--;
        i++;
        if (depth == 0) {
          return content.substring(start, i + 1);
        }
      }
    }
    return null;
  }

  static int? _readInt(String content, String key) {
    final m = RegExp('/$key\\s+([0-9]+)').firstMatch(content);
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  static String? _readWkt(String content) {
    final m = RegExp(r'/WKT\s*\(').firstMatch(content);
    if (m == null) return null;
    // Lê até o parêntese de fechamento balanceado.
    int depth = 0;
    final sb = StringBuffer();
    for (int i = m.end - 1; i < content.length; i++) {
      final c = content[i];
      if (c == '(') {
        depth++;
        if (depth == 1) continue;
      } else if (c == ')') {
        depth--;
        if (depth == 0) break;
      }
      sb.write(c);
    }
    return sb.toString();
  }

  static List<double> _parseNumbers(String s) {
    return RegExp(_num)
        .allMatches(s)
        .map((m) => double.parse(m.group(0)!))
        .toList();
  }

  static List<List<double>> _pairs(List<double> flat) {
    final out = <List<double>>[];
    for (int i = 0; i + 1 < flat.length; i += 2) {
      out.add([flat[i], flat[i + 1]]);
    }
    return out;
  }
}
