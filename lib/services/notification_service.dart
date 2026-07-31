// lib/services/notification_service.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  // Controladores de Stream
  StreamSubscription? _osListener;
  final Map<String, StreamSubscription> _messageListeners = {};

  // Estado
  User? _currentUser;
  String? _clienteNome;
  bool _initialized = false;

  // Cache para evitar notificações duplicadas
  final Set<String> _processedMessages = {};
  DateTime? _serviceStartTime;

  /// Garante que o serviço esteja rodando para o usuário ATUAL. Se o usuário
  /// (uid) ou o nome do cliente mudou desde a última inicialização, descarta o
  /// estado antigo e reinicia — evitando herdar dados do usuário anterior.
  Future<void> ensureForCurrentUser() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) {
      // Sem usuário: encerra qualquer monitoramento remanescente.
      if (_initialized) dispose();
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    final nome = prefs.getString('clienteNome');

    final mudouUsuario = _currentUser?.uid != uid;
    final mudouNome = _clienteNome != nome;

    if (_initialized && !mudouUsuario && !mudouNome) {
      return; // já está correto para este usuário
    }

    if (_initialized) {
      debugPrint('NotificationService: usuário/nome mudou — reiniciando '
          '(uid antigo=${_currentUser?.uid}, novo=$uid)');
      dispose();
    }

    await initialize();
  }

  // Inicializar o serviço
  Future<void> initialize() async {
    if (_initialized) {
      debugPrint('NotificationService: Já inicializado');
      return;
    }

    try {
      _currentUser = _auth.currentUser;
      if (_currentUser == null) {
        debugPrint('NotificationService: Usuário não autenticado');
        return;
      }

      debugPrint(
          'NotificationService: Iniciando para usuário ${_currentUser!.uid}');

      // Buscar nome do cliente do SharedPreferences
      final prefs = await SharedPreferences.getInstance();
      _clienteNome = prefs.getString('clienteNome');

      if (_clienteNome == null || _clienteNome!.isEmpty) {
        debugPrint('NotificationService: Nome do cliente não encontrado');
        return;
      }

      debugPrint('NotificationService: Cliente = $_clienteNome');

      // Marcar hora de início do serviço
      _serviceStartTime = DateTime.now();

      // Configurar notificações locais apenas em dispositivos móveis
      if (!kIsWeb) {
        await _setupLocalNotifications();
      }

      // Iniciar monitoramento
      await _startMonitoring();

      _initialized = true;
      debugPrint('NotificationService: Inicialização completa');
    } catch (e) {
      debugPrint('NotificationService: Erro na inicialização: $e');
    }
  }

  // Configurar notificações locais
  Future<void> _setupLocalNotifications() async {
    try {
      const androidSettings =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      const iosSettings = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );

      const initSettings = InitializationSettings(
        android: androidSettings,
        iOS: iosSettings,
      );

      await _localNotifications.initialize(
        initSettings,
        onDidReceiveNotificationResponse: _onNotificationTap,
      );

      // Criar canal Android
      const androidChannel = AndroidNotificationChannel(
        'agrogeo_messages',
        'Mensagens AgroGeo',
        description: 'Notificações de mensagens da AgroGeo Brasil',
        importance: Importance.high,
        playSound: true,
        enableVibration: true,
        showBadge: true,
      );

      final androidPlugin =
          _localNotifications.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();

      await androidPlugin?.createNotificationChannel(androidChannel);
      debugPrint('NotificationService: Canal Android criado');
    } catch (e) {
      debugPrint(
          'NotificationService: Erro ao configurar notificações locais: $e');
    }
  }

  // Iniciar monitoramento
  Future<void> _startMonitoring() async {
    if (_clienteNome == null) return;

    debugPrint(
        'NotificationService: Iniciando monitoramento para $_clienteNome');

    // Cancelar listeners anteriores
    await _cleanup();

    // Monitorar ordens de serviço do cliente (filtra pelo dono: clienteUid == uid).
    _osListener = _firestore
        .collection('ordensServico')
        .where('clienteUid', isEqualTo: _currentUser?.uid)
        .snapshots()
        .listen(
      (snapshot) {
        debugPrint(
            'NotificationService: ${snapshot.docs.length} OS encontradas para $_clienteNome');

        // Configurar listener para cada OS
        for (var doc in snapshot.docs) {
          final osId = doc.id;
          final osData = doc.data();

          debugPrint(
              'NotificationService: Configurando listener para OS $osId - ${osData['tipoServico']}');

          // Verificar status da OS
          if (osData['status'] == 'concluido') {
            _checkOSCompleted(osId, osData);
          }

          // Monitorar mensagens
          if (!_messageListeners.containsKey(osId)) {
            _monitorMessages(osId, osData);
          }
        }

        // Remover listeners de OS que não existem mais
        final activeOsIds = snapshot.docs.map((doc) => doc.id).toSet();
        _messageListeners.keys.toList().forEach((osId) {
          if (!activeOsIds.contains(osId)) {
            _messageListeners[osId]?.cancel();
            _messageListeners.remove(osId);
            debugPrint('NotificationService: Removido listener da OS $osId');
          }
        });
      },
      onError: (error) {
        debugPrint('NotificationService: Erro ao monitorar OS: $error');
      },
    );
  }

  // Monitorar mensagens de uma OS
  void _monitorMessages(String osId, Map<String, dynamic> osData) {
    debugPrint('NotificationService: Monitorando mensagens da OS $osId');

    _messageListeners[osId] = _firestore
        .collection('ordensServico')
        .doc(osId)
        .collection('mensagens')
        .orderBy('timestamp', descending: true)
        .limit(20)
        .snapshots()
        .listen(
      (snapshot) async {
        for (var change in snapshot.docChanges) {
          if (change.type == DocumentChangeType.added) {
            await _processNewMessage(osId, osData, change.doc);
          }
        }
      },
      onError: (error) {
        debugPrint(
            'NotificationService: Erro ao monitorar mensagens da OS $osId: $error');
      },
    );
  }

  // Processar nova mensagem
  Future<void> _processNewMessage(
    String osId,
    Map<String, dynamic> osData,
    DocumentSnapshot messageDoc,
  ) async {
    try {
      final messageData = messageDoc.data() as Map<String, dynamic>?;
      if (messageData == null) return;

      final messageId = messageDoc.id;

      // Verificar se já processou esta mensagem
      if (_processedMessages.contains(messageId)) return;

      debugPrint('NotificationService: Analisando mensagem $messageId');
      debugPrint('  - senderType: ${messageData['senderType']}');
      debugPrint('  - senderUid: ${messageData['senderUid']}');
      debugPrint('  - senderId: ${messageData['senderId']}');
      debugPrint('  - senderName: ${messageData['senderName']}');
      debugPrint('  - text: ${messageData['text']}');

      // Verificar se é mensagem da equipe (não do cliente)
      final isFromTeam = messageData['senderType'] == 'interno' &&
          messageData['senderId'] != _currentUser?.uid;

      if (!isFromTeam) {
        debugPrint('NotificationService: Mensagem ignorada (não é da equipe)');
        return;
      }

      // Verificar timestamp (cast seguro: docs legados podem ter outro tipo)
      final rawTimestamp = messageData['timestamp'];
      if (rawTimestamp is! Timestamp) {
        debugPrint('NotificationService: Mensagem sem timestamp válido');
        return;
      }

      final messageTime = rawTimestamp.toDate();

      // Só processar mensagens criadas após o início do serviço
      if (_serviceStartTime != null &&
          messageTime.isBefore(_serviceStartTime!)) {
        debugPrint(
            'NotificationService: Mensagem anterior ao início do serviço');
        return;
      }

      // Marcar como processada
      _processedMessages.add(messageId);

      debugPrint(
          'NotificationService: NOVA MENSAGEM DA EQUIPE! Criando notificação...');

      // Criar notificação
      await _createMessageNotification(
        osId: osId,
        osData: osData,
        messageData: messageData,
      );
    } catch (e) {
      debugPrint('NotificationService: Erro ao processar mensagem: $e');
    }
  }

  // Criar notificação de mensagem
  Future<void> _createMessageNotification({
    required String osId,
    required Map<String, dynamic> osData,
    required Map<String, dynamic> messageData,
  }) async {
    try {
      final senderName = messageData['senderName'] ?? 'Equipe AgroGeo';
      final messageText = messageData['text'] ?? 'Nova mensagem';
      final tipoServico = osData['tipoServico'] ?? 'Ordem de Serviço';
      final fazenda = osData['fazenda'] ?? '';

      // Verificar se é arquivo
      final messageType = messageData['type'] ?? 'text';
      final fileName = messageData['fileName'];

      String notificationText = messageText;
      if (messageType == 'file' && fileName != null) {
        notificationText = "📎 Arquivo: $fileName";
      }

      debugPrint(
          'NotificationService: Criando notificação - De: $senderName, Texto: $notificationText');

      // Criar registro no Firestore (contrato app_v1 do Prompt 1: userId,
      // read+lida, createdAt, title, body, osId, clienteId quando existir).
      final clienteId = (osData['clienteId'] ?? '').toString();
      final notificationDoc = await _firestore.collection('notificacoes').add({
        'contrato': 'app_v1',
        'userId': _currentUser!.uid,
        'osId': osId,
        if (clienteId.isNotEmpty) 'clienteId': clienteId,
        'type': 'new_message',
        'title': 'Nova mensagem de $senderName',
        'body': notificationText,
        'osData': {
          'tipoServico': tipoServico,
          'fazenda': fazenda,
          'nomeCliente': osData['nomeCliente'],
        },
        'createdAt': FieldValue.serverTimestamp(),
        'read': false,
        'lida': false,
      });

      debugPrint(
          'NotificationService: Notificação criada no Firestore - ID: ${notificationDoc.id}');

      // Mostrar notificação local (apenas mobile)
      if (!kIsWeb) {
        await _showLocalNotification(
          id: DateTime.now().millisecondsSinceEpoch ~/ 1000,
          title: '$tipoServico - $fazenda',
          body: '$senderName: $notificationText',
          payload: osId,
        );
      }
    } catch (e) {
      debugPrint('NotificationService: Erro ao criar notificação: $e');
    }
  }

  // Verificar OS finalizada
  void _checkOSCompleted(String osId, Map<String, dynamic> osData) {
    // Verificar se já foi notificado
    final key = 'os_completed_$osId';
    if (!_processedMessages.contains(key)) {
      _processedMessages.add(key);

      // Verificar se a OS foi finalizada recentemente (últimas 24h).
      // Cast seguro: docs legados guardam esse campo em formatos variados.
      final dataFinalizado = osData['dataFinalizado'];
      if (dataFinalizado is Timestamp) {
        final finalizadoTime = dataFinalizado.toDate();
        final horasDesdeFinalizacao =
            DateTime.now().difference(finalizadoTime).inHours;

        if (horasDesdeFinalizacao < 24) {
          _createStatusNotification(osId, osData);
        }
      }
    }
  }

  // Criar notificação de status
  Future<void> _createStatusNotification(
      String osId, Map<String, dynamic> osData) async {
    try {
      final tipoServico = osData['tipoServico'] ?? 'Ordem de Serviço';
      final fazenda = osData['fazenda'] ?? '';

      final clienteId = (osData['clienteId'] ?? '').toString();
      await _firestore.collection('notificacoes').add({
        'contrato': 'app_v1',
        'userId': _currentUser!.uid,
        'osId': osId,
        if (clienteId.isNotEmpty) 'clienteId': clienteId,
        'type': 'os_completed',
        'title': 'Ordem de Serviço Finalizada! 🎉',
        'body': 'Sua OS "$tipoServico" foi concluída com sucesso.',
        'osData': {
          'tipoServico': tipoServico,
          'fazenda': fazenda,
          'nomeCliente': osData['nomeCliente'],
        },
        'createdAt': FieldValue.serverTimestamp(),
        'read': false,
        'lida': false,
      });

      // Notificação local
      if (!kIsWeb) {
        await _showLocalNotification(
          id: ('status_$osId').hashCode,
          title: 'OS Finalizada! 🎉',
          body: '$tipoServico - $fazenda foi concluída',
          payload: osId,
        );
      }
    } catch (e) {
      debugPrint(
          'NotificationService: Erro ao criar notificação de status: $e');
    }
  }

  // Mostrar notificação local
  Future<void> _showLocalNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    try {
      const androidDetails = AndroidNotificationDetails(
        'agrogeo_messages',
        'Mensagens AgroGeo',
        channelDescription: 'Notificações de mensagens da AgroGeo Brasil',
        importance: Importance.high,
        priority: Priority.high,
        icon: '@mipmap/ic_launcher',
        color: Color(0xFF388E3C),
        enableVibration: true,
        playSound: true,
        showWhen: true,
      );

      const iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );

      const details = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      await _localNotifications.show(id, title, body, details,
          payload: payload);
      debugPrint('NotificationService: Notificação local exibida');
    } catch (e) {
      debugPrint('NotificationService: Erro ao mostrar notificação local: $e');
    }
  }

  // Quando o usuário toca na notificação
  void _onNotificationTap(NotificationResponse response) {
    final osId = response.payload;
    if (osId != null) {
      debugPrint('NotificationService: Notificação tocada - OS: $osId');
      NotificationNavigator.navigateToOS(osId);
    }
  }

  // Limpar recursos
  Future<void> _cleanup() async {
    await _osListener?.cancel();
    for (var listener in _messageListeners.values) {
      await listener.cancel();
    }
    _messageListeners.clear();
  }

  // Dispose
  void dispose() {
    debugPrint('NotificationService: Dispose chamado');
    _cleanup();
    _processedMessages.clear();
    _initialized = false;
    _serviceStartTime = null;
  }
}

// Navegação global
class NotificationNavigator {
  static Function(String)? _navigateToOS;

  static void setNavigationCallback(Function(String) callback) {
    _navigateToOS = callback;
  }

  static void navigateToOS(String osId) {
    _navigateToOS?.call(osId);
  }
}
