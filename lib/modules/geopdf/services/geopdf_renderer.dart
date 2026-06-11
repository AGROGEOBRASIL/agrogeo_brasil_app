// lib/modules/geopdf/services/geopdf_renderer.dart
//
// Rasteriza a primeira página de um GeoPDF para PNG usando pdfx (PDFium no
// Android / PDFKit no iOS — offline) e mantém um cache em disco para reabrir
// rápido e liberar memória.
//
// As dimensões da imagem renderizada vão no nome do cache (..._p1_WxH.png),
// evitando reler o PDF só para descobrir o tamanho.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pdfx/pdfx.dart';

import '../models/geopdf_map.dart';
import 'geopdf_store.dart';

/// Página renderizada: arquivo PNG + dimensões em pixels.
class RenderedPage {
  final File imageFile;
  final int width;
  final int height;
  const RenderedPage(this.imageFile, this.width, this.height);
}

class GeoPdfRenderer {
  GeoPdfRenderer._();

  /// Maior lado (px) alvo da imagem rasterizada. Equilibra nitidez e memória.
  static const int defaultMaxDimension = 3000;

  static const String _cacheDirName = 'cache';

  static Future<Directory> _cacheDir() async {
    final base = await GeoPdfStore.mapsDir();
    final dir = Directory(p.join(base.path, _cacheDirName));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Renderiza (ou recupera do cache) a 1ª página do mapa.
  static Future<RenderedPage> renderFirstPage(
    GeoPdfMap map, {
    int maxDimension = defaultMaxDimension,
  }) async {
    final cacheDir = await _cacheDir();
    final prefix = '${map.id}_p1_';

    // Cache existente?
    await for (final entry in cacheDir.list()) {
      if (entry is File) {
        final name = p.basename(entry.path);
        if (name.startsWith(prefix) && name.endsWith('.png')) {
          final dims = _parseDims(name);
          if (dims != null) {
            return RenderedPage(entry, dims[0], dims[1]);
          }
        }
      }
    }

    // Renderiza.
    final pdfFile = await GeoPdfStore.fileFor(map);
    if (!await pdfFile.exists()) {
      throw Exception('Arquivo do mapa não encontrado.');
    }

    final document = await PdfDocument.openFile(pdfFile.path);
    try {
      final page = await document.getPage(1);
      try {
        final longest =
            page.width > page.height ? page.width : page.height;
        final scale = (maxDimension / longest).clamp(0.1, 4.0);
        final w = (page.width * scale).round();
        final h = (page.height * scale).round();

        final image = await page.render(
          width: w.toDouble(),
          height: h.toDouble(),
          format: PdfPageImageFormat.png,
          backgroundColor: '#FFFFFF',
        );
        if (image == null) {
          throw Exception('Falha ao renderizar a página do PDF.');
        }

        final outFile =
            File(p.join(cacheDir.path, '$prefix${w}x$h.png'));
        await outFile.writeAsBytes(image.bytes, flush: true);
        return RenderedPage(outFile, w, h);
      } finally {
        await page.close();
      }
    } finally {
      await document.close();
    }
  }

  /// Remove os PNGs em cache de um mapa (chamar ao excluir o mapa).
  static Future<void> clearCacheFor(GeoPdfMap map) async {
    try {
      final cacheDir = await _cacheDir();
      final prefix = '${map.id}_p1_';
      await for (final entry in cacheDir.list()) {
        if (entry is File && p.basename(entry.path).startsWith(prefix)) {
          await entry.delete();
        }
      }
    } catch (_) {
      // cache ausente — ignora.
    }
  }

  static List<int>? _parseDims(String fileName) {
    final m = RegExp(r'_p1_(\d+)x(\d+)\.png$').firstMatch(fileName);
    if (m == null) return null;
    return [int.parse(m.group(1)!), int.parse(m.group(2)!)];
  }
}
