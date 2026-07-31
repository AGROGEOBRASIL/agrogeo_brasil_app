// lib/screens/notifications_panel.dart
//
// Painel de notificações do cliente (coleção `notificacoes`, filtrada por
// userId == uid). Usa NotificacaoApp para aceitar o contrato novo `app_v1` e
// os formatos legados sem crash; ordena localmente por data (a query fica só
// com igualdade — sem exigir índice composto novo). Ao marcar como lida grava
// `read` E `lida` (compat com painel e app antigos).
//
// Os recursos de diagnóstico antigos (varredura da coleção inteira e criação
// de notificações de teste em produção) foram REMOVIDOS.
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:timeago/timeago.dart' as timeago;
import '../models/notificacao_app.dart';
import 'os_chat.dart';
import 'os_detalhes_etapas_page.dart';

class NotificationsPanel extends StatefulWidget {
  const NotificationsPanel({super.key});

  @override
  State<NotificationsPanel> createState() => _NotificationsPanelState();
}

class _NotificationsPanelState extends State<NotificationsPanel> {
  final ScrollController _scrollController = ScrollController();
  bool _isLoading = false;
  String? _userId;

  @override
  void initState() {
    super.initState();
    timeago.setLocaleMessages('pt_br', timeago.PtBrMessages());
    _userId = FirebaseAuth.instance.currentUser?.uid;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Stream<QuerySnapshot> _getNotificationsStream() {
    if (_userId == null) return const Stream.empty();
    return FirebaseFirestore.instance
        .collection('notificacoes')
        .where('userId', isEqualTo: _userId)
        .snapshots();
  }

  Future<void> _markAsRead(String notificationId) async {
    try {
      await FirebaseFirestore.instance
          .collection('notificacoes')
          .doc(notificationId)
          .update({
        'read': true,
        'lida': true,
        'readAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('Erro ao marcar como lida: $e');
    }
  }

  Future<void> _markAllAsRead(List<NotificacaoApp> notificacoes) async {
    if (_userId == null) return;
    setState(() => _isLoading = true);

    try {
      final batch = FirebaseFirestore.instance.batch();
      final col = FirebaseFirestore.instance.collection('notificacoes');
      for (final n in notificacoes.where((n) => !n.lida)) {
        batch.update(col.doc(n.id), {
          'read': true,
          'lida': true,
          'readAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Todas as notificações foram marcadas como lidas'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erro ao marcar notificações: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleNotificationTap(NotificacaoApp n) async {
    final osId = n.osId;
    if (osId == null) return;

    try {
      final osDoc = await FirebaseFirestore.instance
          .collection('ordensServico')
          .doc(osId)
          .get();

      if (!mounted) return;

      // O.S. inexistente: ainda navega com os dados guardados na notificação
      // (telas tratam osId ausente com mensagem própria).
      final osData = osDoc.data() ?? n.osData;
      _navigateBasedOnType(n.type, osData, osId);

      if (!n.lida) {
        await _markAsRead(n.id);
      }
    } catch (e) {
      debugPrint('Erro ao processar notificação: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível abrir esta notificação.'),
          ),
        );
      }
    }
  }

  void _navigateBasedOnType(
      String type, Map<String, dynamic> osData, String osId) {
    if (!mounted) return;

    switch (type) {
      case 'etapa_concluida':
      case 'etapa_atualizada':
      case 'os_completed':
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => OsDetalhesEtapasPage(
              osId: osId,
              osTitle:
                  '${osData['tipoServico'] ?? 'Serviço'} - ${osData['fazenda'] ?? 'Fazenda'}',
              nomeCliente: osData['nomeCliente'] ?? 'Cliente',
              nomeFazenda: osData['fazenda'] ?? 'Fazenda',
              tipoServicoOs: osData['tipoServico'] ?? '',
              dataCriacaoOs: osData['dataCriacao'] is Timestamp
                  ? osData['dataCriacao'] as Timestamp
                  : Timestamp.now(),
            ),
          ),
        );
        break;

      case 'new_message':
      default:
        // Mensagem nova (e demais tipos): abre o chat da O.S.
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => OsChatScreen(
              osId: osId,
              osTitle:
                  '${osData['tipoServico'] ?? 'Serviço'} - ${osData['fazenda'] ?? 'Fazenda'}',
              clienteNome: osData['nomeCliente'] ?? 'Cliente',
              nomeFazenda: osData['fazenda'] ?? 'Fazenda',
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_userId == null) {
      return Scaffold(
        backgroundColor: Colors.grey[50],
        appBar: _appBar(const []),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.error_outline, size: 64, color: Colors.red[300]),
              const SizedBox(height: 16),
              Text('Usuário não autenticado',
                  style: TextStyle(color: Colors.red[700], fontSize: 16)),
            ],
          ),
        ),
      );
    }

    return StreamBuilder<QuerySnapshot>(
      stream: _getNotificationsStream(),
      builder: (context, snapshot) {
        List<NotificacaoApp> notificacoes = const [];
        if (snapshot.hasData) {
          notificacoes = snapshot.data!.docs
              .map((doc) => NotificacaoApp.fromMap(
                  doc.id, doc.data() as Map<String, dynamic>))
              .toList()
            ..sort(NotificacaoApp.compareRecentesPrimeiro);
        }

        return Scaffold(
          backgroundColor: Colors.grey[50],
          appBar: _appBar(notificacoes),
          body: _body(snapshot, notificacoes),
        );
      },
    );
  }

  PreferredSizeWidget _appBar(List<NotificacaoApp> notificacoes) {
    final hasUnread = notificacoes.any((n) => !n.lida);
    return AppBar(
      elevation: 0,
      backgroundColor: Colors.white,
      title: const Text(
        'Notificações',
        style: TextStyle(
          color: Colors.black87,
          fontWeight: FontWeight.bold,
        ),
      ),
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_ios, color: Colors.black87),
        onPressed: () => Navigator.pop(context),
      ),
      actions: [
        IconButton(
          icon: Icon(
            hasUnread ? Icons.mark_email_read : Icons.done_all,
            color: hasUnread ? Colors.green : Colors.grey,
          ),
          onPressed: hasUnread && !_isLoading
              ? () => _markAllAsRead(notificacoes)
              : null,
          tooltip: 'Marcar todas como lidas',
        ),
      ],
    );
  }

  Widget _body(
      AsyncSnapshot<QuerySnapshot> snapshot, List<NotificacaoApp> notificacoes) {
    if (snapshot.hasError) {
      final ehPermissao =
          snapshot.error.toString().contains('permission-denied');
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.error_outline, size: 64, color: Colors.red[300]),
              const SizedBox(height: 16),
              Text(
                ehPermissao
                    ? 'Sem permissão para carregar suas notificações. '
                        'Saia e entre novamente; se persistir, fale com a AGROGEO.'
                    : 'Erro ao carregar notificações: ${snapshot.error}',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.red[700]),
              ),
            ],
          ),
        ),
      );
    }

    if (snapshot.connectionState == ConnectionState.waiting) {
      return const Center(child: CircularProgressIndicator());
    }

    if (notificacoes.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.notifications_off_outlined,
              size: 80,
              color: Colors.grey[400],
            ),
            const SizedBox(height: 16),
            Text(
              'Nenhuma notificação',
              style: TextStyle(
                fontSize: 18,
                color: Colors.grey[600],
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Você será notificado quando houver novidades',
              style: TextStyle(
                fontSize: 14,
                color: Colors.grey[500],
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: notificacoes.length,
      itemBuilder: (context, index) =>
          _buildNotificationItem(notificacoes[index]),
    );
  }

  Widget _buildNotificationItem(NotificacaoApp n) {
    final bool isRead = n.lida;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      elevation: isRead ? 1 : 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isRead ? Colors.transparent : Colors.green.withOpacity(0.3),
          width: isRead ? 0 : 2,
        ),
      ),
      child: InkWell(
        onTap: n.osId != null ? () => _handleNotificationTap(n) : null,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color:
                      isRead ? Colors.grey[100] : Colors.green.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  _getIconForNotificationType(n.type),
                  color: isRead ? Colors.grey[600] : Colors.green,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      n.title,
                      style: TextStyle(
                        fontWeight:
                            isRead ? FontWeight.normal : FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      n.body,
                      style: TextStyle(
                        color: Colors.grey[600],
                        fontSize: 14,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (n.createdAt != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        timeago.format(n.createdAt!, locale: 'pt_br'),
                        style: TextStyle(
                          color: Colors.grey[500],
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (!isRead)
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(left: 8, top: 6),
                  decoration: const BoxDecoration(
                    color: Colors.green,
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _getIconForNotificationType(String? type) {
    switch (type) {
      case 'new_message':
        return Icons.message_rounded;
      case 'os_completed':
        return Icons.check_circle_rounded;
      case 'etapa_concluida':
      case 'etapa_atualizada':
        return Icons.task_alt_rounded;
      default:
        return Icons.notifications_rounded;
    }
  }
}
