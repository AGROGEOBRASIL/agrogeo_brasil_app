// lib/modules/geopdf/services/pending_import_store.dart
//
// Importação pendente do "Abrir com": quando o usuário abre um PDF/KML com o
// app DESLOGADO, o arquivo é copiado imediatamente do cache (volátil — o
// Android pode limpá-lo) para uma área PERSISTENTE e privada do app
// (documents/geopdf_pendentes/), e um registro durável fica em
// SharedPreferences. Depois do login o main.dart consome a pendência UMA
// única vez (consumir = remover o registro ANTES de importar, para retomadas
// concorrentes/repetidas não duplicarem — a dedup por hash do importador é a
// segunda linha de defesa).
//
// Sem dependência de Firebase/rede: sobrevive a fechar e reabrir o app no
// meio do login e funciona offline.

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Registro de um arquivo aguardando login para ser importado.
class PendingImport {
  /// Caminho persistente do arquivo copiado (dentro do app).
  final String storedPath;

  /// Nome original (para título/mensagens).
  final String originalName;

  /// Quando foi recebido (millis desde epoch).
  final int receivedAtMillis;

  const PendingImport({
    required this.storedPath,
    required this.originalName,
    required this.receivedAtMillis,
  });

  Map<String, dynamic> toJson() => {
        'storedPath': storedPath,
        'originalName': originalName,
        'receivedAtMillis': receivedAtMillis,
      };

  factory PendingImport.fromJson(Map<String, dynamic> json) => PendingImport(
        storedPath: json['storedPath'] as String,
        originalName: json['originalName'] as String,
        receivedAtMillis: (json['receivedAtMillis'] as num?)?.toInt() ?? 0,
      );
}

class PendingImportStore {
  PendingImportStore._();

  static const String _prefsKey = 'geopdf_pending_import_v1';
  static const String _dirName = 'geopdf_pendentes';

  static Future<Directory> _dir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, _dirName));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Copia [src] para a área persistente e registra a pendência (substitui
  /// pendência anterior, se houver — vale a última recebida).
  static Future<PendingImport> stash(File src, {String? originalName}) async {
    final dir = await _dir();
    final name = originalName ?? p.basename(src.path);
    final storedName =
        '${DateTime.now().millisecondsSinceEpoch}_${_sanitize(name)}';
    final dest = File(p.join(dir.path, storedName));
    await src.copy(dest.path);

    final pendencia = PendingImport(
      storedPath: dest.path,
      originalName: name,
      receivedAtMillis: DateTime.now().millisecondsSinceEpoch,
    );

    // Remove o arquivo da pendência anterior antes de sobrescrever o registro.
    final anterior = await peek();
    if (anterior != null && anterior.storedPath != dest.path) {
      try {
        final f = File(anterior.storedPath);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, jsonEncode(pendencia.toJson()));
    return pendencia;
  }

  /// Lê a pendência sem consumir (null se não houver ou se o arquivo sumiu).
  static Future<PendingImport?> peek() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final pendencia =
          PendingImport.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      if (!await File(pendencia.storedPath).exists()) {
        await prefs.remove(_prefsKey);
        return null;
      }
      return pendencia;
    } catch (_) {
      await prefs.remove(_prefsKey);
      return null;
    }
  }

  /// Consome a pendência: remove o REGISTRO primeiro e devolve os dados.
  /// Quem chamar importa o arquivo e depois chama [cleanupFile]. Chamadas
  /// repetidas devolvem null — retomada acontece exatamente uma vez.
  static Future<PendingImport?> consume() async {
    final pendencia = await peek();
    if (pendencia == null) return null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsKey);
    return pendencia;
  }

  /// Apaga o arquivo persistido de uma pendência já processada.
  static Future<void> cleanupFile(PendingImport pendencia) async {
    try {
      final f = File(pendencia.storedPath);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  static String _sanitize(String name) =>
      name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_').trim();
}
