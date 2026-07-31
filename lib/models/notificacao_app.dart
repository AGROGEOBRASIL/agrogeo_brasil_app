// lib/models/notificacao_app.dart
//
// Modelo tolerante das notificações do app (coleção `notificacoes`).
// Aceita, sem crash e sem cast forçado:
//  - contrato NOVO `app_v1` (Prompt 1): {contrato, userId, read, lida,
//    createdAt, title, body, osId, clienteId, dados/osData};
//  - legado do APP: {userId, osId, type, title, body, osData, createdAt
//    (Timestamp), read} — sem `lida`/`contrato`;
//  - legado do PAINEL: campos em português ({titulo, corpo/mensagem,
//    criadoEm/data, lida, tipo}), datas como Timestamp, {seconds}, ISO ou
//    millis.
//
// Função PURA (sem Firestore import obrigatório: Timestamp é detectado por
// duck-typing via toDate()), para rodar em teste de VM.

class NotificacaoApp {
  final String id;
  final String title;
  final String body;
  final String type;
  final String? osId;
  final String? clienteId;
  final bool lida;
  final DateTime? createdAt;
  final Map<String, dynamic> osData;

  const NotificacaoApp({
    required this.id,
    required this.title,
    required this.body,
    required this.type,
    required this.lida,
    this.osId,
    this.clienteId,
    this.createdAt,
    this.osData = const {},
  });

  static String _texto(dynamic v) => (v ?? '').toString().trim();

  static String? _textoOuNull(dynamic v) {
    final s = _texto(v);
    return s.isEmpty ? null : s;
  }

  /// true somente com `true` explícito (bool ou string). Ausente/null = false.
  static bool _bool(dynamic v) {
    if (v is bool) return v;
    if (v is String) return v.toLowerCase() == 'true';
    return false;
  }

  /// Converte Timestamp (duck-typing), {seconds}, ISO-8601 ou millis.
  static DateTime? parseData(dynamic v) {
    if (v == null) return null;
    if (v is DateTime) return v;
    try {
      final d = (v as dynamic).toDate();
      if (d is DateTime) return d;
    } catch (_) {}
    if (v is Map && v['seconds'] is num) {
      return DateTime.fromMillisecondsSinceEpoch(
          ((v['seconds'] as num) * 1000).toInt());
    }
    if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt());
    if (v is String) return DateTime.tryParse(v);
    return null;
  }

  factory NotificacaoApp.fromMap(String id, Map<String, dynamic> data) {
    // read (app) e lida (app_v1/painel) coexistem: qualquer um true = lida.
    final lida = _bool(data['read']) || _bool(data['lida']);

    final osDataRaw = data['osData'] ?? data['dados'];
    final osData = osDataRaw is Map
        ? Map<String, dynamic>.from(osDataRaw)
        : <String, dynamic>{};

    return NotificacaoApp(
      id: id,
      title: _texto(data['title']).isNotEmpty
          ? _texto(data['title'])
          : (_texto(data['titulo']).isNotEmpty
              ? _texto(data['titulo'])
              : 'Nova notificação'),
      body: _texto(data['body']).isNotEmpty
          ? _texto(data['body'])
          : (_texto(data['corpo']).isNotEmpty
              ? _texto(data['corpo'])
              : _texto(data['mensagem'])),
      type: _texto(data['type']).isNotEmpty
          ? _texto(data['type'])
          : _texto(data['tipo']),
      osId: _textoOuNull(data['osId']) ?? _textoOuNull(data['ordemServicoId']),
      clienteId: _textoOuNull(data['clienteId']),
      lida: lida,
      createdAt: parseData(
          data['createdAt'] ?? data['criadoEm'] ?? data['data']),
      osData: osData,
    );
  }

  /// Ordena mais recentes primeiro; sem data vai para o fim.
  static int compareRecentesPrimeiro(NotificacaoApp a, NotificacaoApp b) {
    final da = a.createdAt;
    final db = b.createdAt;
    if (da == null && db == null) return 0;
    if (da == null) return 1;
    if (db == null) return -1;
    return db.compareTo(da);
  }
}
