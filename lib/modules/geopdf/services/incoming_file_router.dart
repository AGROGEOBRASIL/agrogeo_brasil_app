// lib/modules/geopdf/services/incoming_file_router.dart
//
// Roteia um arquivo recebido do sistema ("Abrir com") para o fluxo certo do
// módulo GeoPDF:
//   - .pdf -> importa como GeoPDF (GeoPdfImporter) e abre o mapa. Sem
//     georreferenciamento, importa mesmo assim com aviso.
//   - .kml -> importa as medições: em 1 mapa direto; vários -> dialog de
//     escolha; nenhum -> avisa que precisa de um GeoPDF antes.
// Erros (corrompido, extensão desconhecida) viram snackbar — nunca crash.
//
// Usa o navigatorKey/scaffoldMessengerKey globais (passados pelo main.dart),
// pois é acionado fora da árvore de widgets (cold/warm start).

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../models/geopdf_map.dart';
import '../screens/geopdf_map_page.dart';
import 'geopdf_importer.dart';
import 'geopdf_store.dart';
import 'measurement_importer.dart';

enum IncomingFileKind { pdf, kml, unknown }

/// Classifica o arquivo pela extensão (case-insensitive). Pura/testável.
IncomingFileKind incomingFileKind(String path) {
  final ext = p.extension(path).toLowerCase();
  if (ext == '.pdf') return IncomingFileKind.pdf;
  if (ext == '.kml') return IncomingFileKind.kml;
  return IncomingFileKind.unknown;
}

/// Classifica pelos PRIMEIROS BYTES do arquivo, quando a extensão falha (ex.:
/// WhatsApp entrega content:// opaco sem `.kml` no nome). Pura/testável.
///   - `%PDF` no início    -> PDF
///   - XML contendo `<kml` -> KML (tolera BOM, declaração e namespace)
IncomingFileKind sniffFileKind(List<int> bytes) {
  if (bytes.isEmpty) return IncomingFileKind.unknown;
  // %PDF (25 50 44 46) — assinatura no início do arquivo.
  if (bytes.length >= 4 &&
      bytes[0] == 0x25 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x44 &&
      bytes[3] == 0x46) {
    return IncomingFileKind.pdf;
  }
  // Remove BOM UTF-8 e decodifica de forma tolerante a bytes inválidos.
  var b = bytes;
  if (b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) {
    b = b.sublist(3);
  }
  final text = utf8.decode(b, allowMalformed: true).toLowerCase();
  if (text.contains('<kml')) return IncomingFileKind.kml;
  return IncomingFileKind.unknown;
}

class IncomingFileRouter {
  static const Color _green = Color(0xFF388E3C);

  final GlobalKey<NavigatorState> navigatorKey;
  final GlobalKey<ScaffoldMessengerState> messengerKey;

  bool _busy = false;

  IncomingFileRouter({
    required this.navigatorKey,
    required this.messengerKey,
  });

  Future<void> handle(String path) async {
    if (_busy) return; // evita reentrância (cold + warm quase simultâneos)
    _busy = true;
    debugPrint('🟢 incoming handle: $path');
    try {
      // 1ª tentativa: pela extensão. 2ª: sniffing de conteúdo (robusto a
      // content:// opaco sem extensão — WhatsApp, e-mail, Drive...).
      var kind = incomingFileKind(path);
      if (kind == IncomingFileKind.unknown) {
        kind = await _sniffKind(path);
        debugPrint('🟢 incoming sniff -> $kind');
      }
      switch (kind) {
        case IncomingFileKind.pdf:
          await _handlePdf(path);
          break;
        case IncomingFileKind.kml:
          await _handleKml(path);
          break;
        case IncomingFileKind.unknown:
          _snack('Tipo não suportado (arquivo: ${p.basename(path)}). '
              'Abra um .pdf ou .kml.');
          break;
      }
    } catch (e) {
      debugPrint('🟢 incoming erro: $e');
      _snack('Não foi possível abrir o arquivo.');
    } finally {
      _busy = false;
    }
  }

  /// Lê os primeiros bytes do arquivo e classifica por conteúdo.
  Future<IncomingFileKind> _sniffKind(String path) async {
    try {
      final f = File(path);
      final len = await f.length();
      final n = len < 2048 ? len : 2048;
      final raf = await f.open();
      try {
        final bytes = await raf.read(n);
        return sniffFileKind(bytes);
      } finally {
        await raf.close();
      }
    } catch (_) {
      return IncomingFileKind.unknown;
    }
  }

  Future<void> _handlePdf(String path) async {
    final result = await GeoPdfImporter.importFromFile(
      File(path),
      originalName: p.basename(path),
    );
    if (result.isSuccess) {
      final map = result.map!;
      _openMap(map);
      _snack(map.isGeoreferenced
          ? 'Mapa importado: ${map.title}'
          : 'Importado, mas sem georreferenciamento: ${map.title}');
    } else if (!result.cancelled) {
      _snack('Erro ao importar o PDF: ${result.error}');
    }
  }

  Future<void> _handleKml(String path) async {
    final String content;
    try {
      content = await File(path).readAsString();
    } catch (e) {
      _snack('Não foi possível ler o arquivo KML.');
      return;
    }

    final maps = await GeoPdfStore.loadAll();
    if (maps.isEmpty) {
      _snack('Importe um GeoPDF primeiro para guardar as medições do KML.');
      return;
    }

    final GeoPdfMap? target =
        maps.length == 1 ? maps.first : await _chooseMap(maps);
    if (target == null) return; // cancelado ou sem contexto

    try {
      final outcome =
          await MeasurementImporter.importKmlString(target, content);
      if (outcome.imported == 0) {
        _snack('Nenhum polígono encontrado neste KML.');
        return;
      }
      _openMap(target);
      _snack(MeasurementImporter.summaryMessage(outcome));
    } on FormatException catch (e) {
      _snack(e.message);
    }
  }

  Future<GeoPdfMap?> _chooseMap(List<GeoPdfMap> maps) async {
    final ctx = navigatorKey.currentContext;
    if (ctx == null) return null;
    return showDialog<GeoPdfMap>(
      context: ctx,
      builder: (dctx) => SimpleDialog(
        title: const Text('Importar medições em qual mapa?'),
        children: [
          for (final m in maps)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dctx, m),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.map, color: _green),
                title: Text(m.title,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dctx),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('Cancelar'),
            ),
          ),
        ],
      ),
    );
  }

  void _openMap(GeoPdfMap map) {
    navigatorKey.currentState?.push(
      MaterialPageRoute(builder: (_) => GeoPdfMapPage(map: map)),
    );
  }

  void _snack(String msg) {
    messengerKey.currentState?.showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.black87),
    );
  }
}
