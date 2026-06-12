// lib/modules/geopdf/services/incoming_file_service.dart
//
// Ponte Dart <-> nativo para arquivos que abrem o app pelo "Abrir com" do
// sistema (WhatsApp, Gmail, Arquivos...). O lado nativo (MainActivity no
// Android, AppDelegate no iOS) copia o stream content:// para o cache do app e
// devolve um caminho de arquivo já legível.
//
//  - getInitialFile(): caminho do arquivo que abriu o app em COLD START (app
//    estava fechado). Consome uma vez.
//  - init(onFile): registra o callback para WARM START (app já aberto) — o
//    nativo chama "onFile" via invokeMethod.

import 'package:flutter/services.dart';

class IncomingFileService {
  IncomingFileService._();

  static const MethodChannel _channel =
      MethodChannel('agrogeo_brasil_app/incoming_files');

  static void Function(String path)? _onFile;

  /// Registra o handler de arquivos recebidos com o app já aberto (warm start).
  static void init(void Function(String path) onFile) {
    _onFile = onFile;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onFile') {
        final path = call.arguments as String?;
        if (path != null && path.isNotEmpty) {
          _onFile?.call(path);
        }
      }
      return null;
    });
  }

  /// Caminho do arquivo que abriu o app no cold start, ou null. Consome.
  static Future<String?> getInitialFile() async {
    try {
      return await _channel.invokeMethod<String>('getInitialFile');
    } catch (_) {
      return null;
    }
  }
}
