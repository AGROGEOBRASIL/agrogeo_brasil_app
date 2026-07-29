// lib/screens/notifications_panel.dart
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'os_chat.dart';
import 'os_detalhes_etapas_page.dart'; // Importar a tela de etapas

class NotificationsPanel extends StatefulWidget {
  const NotificationsPanel({super.key});

  @override
  State<NotificationsPanel> createState() => _NotificationsPanelState();
}

class _NotificationsPanelState extends State<NotificationsPanel> {
  final ScrollController _scrollController = ScrollController();
  bool _isLoading = false;
  String? _userId;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    // Configurar timeago em português
    timeago.setLocaleMessages('pt_br', timeago.PtBrMessages());
    _userId = FirebaseAuth.instance.currentUser?.uid;

    // Debug: verificar se temos usuário
    debugPrint('NotificationsPanel: userId = $_userId');

    if (_userId == null) {
      setState(() {
        _errorMessage = 'Usuário não autenticado';
      });
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Stream<QuerySnapshot> _getNotificationsStream() {
    if (_userId == null) {
      debugPrint('NotificationsPanel: userId é null, retornando stream vazio');
      return const Stream.empty();
    }

    debugPrint(
        'NotificationsPanel: Criando stream de notificações para userId: $_userId');

    // Primeiro vamos buscar sem ordenação para debug
    return FirebaseFirestore.instance
        .collection('notificacoes')
        .where('userId', isEqualTo: _userId)
        .snapshots();
  }

  // Função de debug para verificar se existem notificações
  Future<void> _debugCheckNotifications() async {
    try {
      debugPrint('DEBUG: Verificando notificações...');

      // 1. Verificar todas as notificações
      final allNotifications =
          await FirebaseFirestore.instance.collection('notificacoes').get();

      debugPrint(
          'DEBUG: Total de notificações no banco: ${allNotifications.docs.length}');

      // 2. Verificar notificações do usuário atual
      final userNotifications = await FirebaseFirestore.instance
          .collection('notificacoes')
          .where('userId', isEqualTo: _userId)
          .get();

      debugPrint(
          'DEBUG: Notificações do usuário $_userId: ${userNotifications.docs.length}');

      // 3. Listar algumas notificações para debug
      for (var doc in userNotifications.docs.take(3)) {
        final data = doc.data();
        debugPrint('DEBUG: Notificação ${doc.id}:');
        debugPrint('  - userId: ${data['userId']}');
        debugPrint('  - type: ${data['type']}');
        debugPrint('  - title: ${data['title']}');
        debugPrint('  - read: ${data['read']}');
        debugPrint('  - createdAt: ${data['createdAt']}');
      }

      // 4. Se não há notificações, criar notificações de teste de diferentes tipos
      if (userNotifications.docs.isEmpty && _userId != null) {
        debugPrint('DEBUG: Criando notificações de teste...');

        // Notificação de mensagem
        await FirebaseFirestore.instance.collection('notificacoes').add({
          'userId': _userId,
          'type': 'new_message',
          'title': 'Nova mensagem na OS',
          'body': 'Você recebeu uma nova mensagem sobre o serviço.',
          'createdAt': FieldValue.serverTimestamp(),
          'read': false,
          'osId': 'os_teste_123', // ID de teste
          'osData': {
            'tipoServico': 'Pulverização',
            'fazenda': 'Fazenda São João',
            'nomeCliente': 'João Silva',
          }
        });

        // Notificação de etapa concluída
        await FirebaseFirestore.instance.collection('notificacoes').add({
          'userId': _userId,
          'type': 'etapa_concluida',
          'title': 'Etapa Concluída',
          'body': 'A etapa "Preparação do Solo" foi concluída.',
          'createdAt': FieldValue.serverTimestamp(),
          'read': false,
          'osId': 'os_teste_456', // ID de teste
          'osData': {
            'tipoServico': 'Plantio',
            'fazenda': 'Fazenda Santa Maria',
            'nomeCliente': 'Maria Santos',
            'dataCriacao': Timestamp.now(),
          }
        });

        debugPrint('DEBUG: Notificações de teste criadas!');
      }
    } catch (e) {
      debugPrint('DEBUG ERROR: $e');
    }
  }

  Future<void> _markAsRead(String notificationId) async {
    try {
      await FirebaseFirestore.instance
          .collection('notificacoes')
          .doc(notificationId)
          .update({
        'read': true,
        'readAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('Erro ao marcar como lida: $e');
    }
  }

  Future<void> _markAllAsRead() async {
    setState(() => _isLoading = true);

    try {
      if (_userId == null) return;

      final batch = FirebaseFirestore.instance.batch();
      final unreadNotifications = await FirebaseFirestore.instance
          .collection('notificacoes')
          .where('userId', isEqualTo: _userId)
          .where('read', isEqualTo: false)
          .get();

      for (var doc in unreadNotifications.docs) {
        batch.update(doc.reference, {
          'read': true,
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
      setState(() => _isLoading = false);
    }
  }

  Future<void> _handleNotificationTap(Map<String, dynamic> notification) async {
    final notificationType = notification['type'] ?? '';
    final osId = notification['osId'];

    debugPrint('Notificação tocada - Tipo: $notificationType, OS ID: $osId');

    if (osId == null) {
      debugPrint('NotificationsPanel: osId é null');
      return;
    }

    // Buscar dados da OS
    try {
      final osDoc = await FirebaseFirestore.instance
          .collection('ordensServico')
          .doc(osId)
          .get();

      if (!osDoc.exists || !mounted) {
        debugPrint('NotificationsPanel: OS não existe ou widget desmontado');

        // Se a OS não existe mas temos dados de teste, usar eles
        if (notification['osData'] != null && mounted) {
          _navigateBasedOnType(notificationType, notification['osData'], osId);
        }
        return;
      }

      final osData = osDoc.data()!;

      // Navegar baseado no tipo de notificação
      _navigateBasedOnType(notificationType, osData, osId);

      // Marcar como lida
      if (!notification['read']) {
        await _markAsRead(notification['id']);
      }
    } catch (e) {
      debugPrint('Erro ao processar notificação: $e');
    }
  }

  void _navigateBasedOnType(
      String type, Map<String, dynamic> osData, String osId) {
    if (!mounted) return;

    debugPrint('Navegando baseado no tipo: $type');

    switch (type) {
      case 'new_message':
        // Navegar para o chat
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
        break;

      case 'etapa_concluida':
      case 'etapa_atualizada':
      case 'os_completed':
        // Navegar para a tela de etapas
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
              dataCriacaoOs: osData['dataCriacao'] ?? Timestamp.now(),
            ),
          ),
        );
        break;

      case 'test':
        // Para notificações de teste, mostrar um diálogo
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Notificação de Teste'),
            content: Text('Esta é uma notificação de teste.\nOS ID: $osId'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('OK'),
              ),
            ],
          ),
        );
        break;

      default:
        // Para outros tipos, navegar para o chat como padrão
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
    return Scaffold(
      backgroundColor: Colors.grey[50],
      appBar: AppBar(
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
          // Botão de debug
          IconButton(
            icon: const Icon(Icons.bug_report, color: Colors.orange),
            onPressed: _debugCheckNotifications,
            tooltip: 'Debug',
          ),
          StreamBuilder<QuerySnapshot>(
            stream: _getNotificationsStream(),
            builder: (context, snapshot) {
              final hasUnread = snapshot.hasData &&
                  snapshot.data!.docs.any(
                      (doc) => !(doc.data() as Map<String, dynamic>)['read']);

              return IconButton(
                icon: Icon(
                  hasUnread ? Icons.mark_email_read : Icons.done_all,
                  color: hasUnread ? Colors.green : Colors.grey,
                ),
                onPressed: hasUnread && !_isLoading ? _markAllAsRead : null,
                tooltip: 'Marcar todas como lidas',
              );
            },
          ),
        ],
      ),
      body: _errorMessage != null
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.error_outline, size: 64, color: Colors.red[300]),
                  const SizedBox(height: 16),
                  Text(_errorMessage!,
                      style: TextStyle(color: Colors.red[700], fontSize: 16)),
                ],
              ),
            )
          : StreamBuilder<QuerySnapshot>(
              stream: _getNotificationsStream(),
              builder: (context, snapshot) {
                debugPrint(
                    'NotificationsPanel StreamBuilder: ${snapshot.connectionState}');

                if (snapshot.hasError) {
                  debugPrint('NotificationsPanel Error: ${snapshot.error}');
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.error_outline,
                            size: 64, color: Colors.red[300]),
                        const SizedBox(height: 16),
                        Text('Erro: ${snapshot.error}',
                            style: TextStyle(color: Colors.red[700])),
                      ],
                    ),
                  );
                }

                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                debugPrint(
                    'NotificationsPanel: Documentos recebidos: ${snapshot.data?.docs.length ?? 0}');

                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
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
                        const SizedBox(height: 24),
                        ElevatedButton.icon(
                          onPressed: _debugCheckNotifications,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Verificar Notificações'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.green,
                          ),
                        ),
                      ],
                    ),
                  );
                }

                // Lista simples de notificações (sem agrupamento por enquanto)
                return RefreshIndicator(
                  onRefresh: () async {
                    await Future.delayed(const Duration(seconds: 1));
                  },
                  child: ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: snapshot.data!.docs.length,
                    itemBuilder: (context, index) {
                      final doc = snapshot.data!.docs[index];
                      final notification = {
                        ...doc.data() as Map<String, dynamic>,
                        'id': doc.id
                      };
                      return _buildSimpleNotificationItem(notification);
                    },
                  ),
                );
              },
            ),
    );
  }

  Widget _buildSimpleNotificationItem(Map<String, dynamic> notification) {
    final bool isRead = notification['read'] ?? false;
    final createdAt = notification['createdAt']?.toDate();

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
        onTap: notification['osId'] != null
            ? () => _handleNotificationTap(notification)
            : null,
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
                  _getIconForNotificationType(notification['type']),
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
                      notification['title'] ?? 'Nova notificação',
                      style: TextStyle(
                        fontWeight:
                            isRead ? FontWeight.normal : FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      notification['body'] ?? '',
                      style: TextStyle(
                        color: Colors.grey[600],
                        fontSize: 14,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (createdAt != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        timeago.format(createdAt, locale: 'pt_br'),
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
      case 'test':
        return Icons.info_rounded;
      default:
        return Icons.notifications_rounded;
    }
  }
}
