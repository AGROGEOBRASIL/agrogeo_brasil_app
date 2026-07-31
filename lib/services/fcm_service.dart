// lib/services/fcm_service.dart
//
// Ciclo de vida do token FCM + notificação local para push em foreground.
//
// Responsabilidades (e limites):
//  - pedir permissão de notificação;
//  - salvar o token em dispositivosTokens/{uid} e mantê-lo vivo via
//    onTokenRefresh (token muda em reinstalação/restauração/rotação do FCM);
//  - desassociar o token no LOGOUT (best-effort com timeout curto — logout
//    offline nunca pode ficar bloqueado esperando rede);
//  - exibir notificação local quando um push chega com o app em foreground.
//
// O CLIQUE em notificação é tratado num ÚNICO lugar: main.dart
// (onMessageOpenedApp/getInitialMessage -> _navigateToOS), que busca os dados
// reais da O.S. Este serviço NÃO navega — antes havia um segundo handler aqui
// e o mesmo toque abria dois chats (um deles com placeholders).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class FCMService {
  // Singleton: vários pontos do app chamam inicializarNotificacoes(); os
  // listeners (onMessage/onTokenRefresh) devem ser registrados uma única vez.
  static final FCMService _instance = FCMService._internal();
  factory FCMService() => _instance;
  FCMService._internal();

  final FirebaseMessaging _fcm = FirebaseMessaging.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  bool _listenersRegistrados = false;
  StreamSubscription<String>? _tokenRefreshSub;

  /// Solicita permissão de notificação (Android 13+ e iOS)
  Future<void> requestPermission() async {
    NotificationSettings settings = await _fcm.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );

    if (settings.authorizationStatus == AuthorizationStatus.authorized) {
      debugPrint('✅ Permissão de notificação concedida');
    } else {
      debugPrint('🚫 Permissão de notificação negada');
    }
  }

  /// Salva o token FCM do usuário logado em dispositivosTokens/{uid}.
  Future<void> salvarToken() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      final token = await _fcm.getToken();
      if (token != null) {
        await _gravarToken(user.uid, token);
        debugPrint('🔐 Token FCM salvo para ${user.uid}');
      }
    } catch (e) {
      // Sem rede/serviço indisponível: o onTokenRefresh recupera depois.
      debugPrint('FCM: falha ao salvar token: $e');
    }
  }

  Future<void> _gravarToken(String uid, String token) {
    return _firestore.collection('dispositivosTokens').doc(uid).set({
      'token': token,
      'atualizadoEm': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Desassocia o token do usuário ANTES do signOut, para o dispositivo não
  /// continuar recebendo push do usuário anterior. Best-effort: timeout curto
  /// e erros engolidos — logout offline precisa funcionar.
  Future<void> removerTokenAtual() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      await _firestore
          .collection('dispositivosTokens')
          .doc(user.uid)
          .delete()
          .timeout(const Duration(seconds: 4));
      debugPrint('FCM: token desassociado de ${user.uid}');
    } catch (e) {
      debugPrint('FCM: não foi possível desassociar o token (segue o logout): $e');
    }
    try {
      // Invalida o token no aparelho; o próximo login gera um novo.
      await _fcm.deleteToken().timeout(const Duration(seconds: 4));
    } catch (e) {
      debugPrint('FCM: deleteToken falhou (ok offline): $e');
    }
  }

  /// Inicializa permissões, token (com refresh) e notificação em foreground.
  Future<void> inicializarNotificacoes() async {
    await requestPermission();
    await salvarToken();
    await _configurarNotificacoesLocais();
    _registrarListeners();
  }

  /// Configura notificações locais para foreground
  Future<void> _configurarNotificacoesLocais() async {
    const AndroidInitializationSettings androidInit =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    const InitializationSettings initSettings =
        InitializationSettings(android: androidInit);

    await _localNotifications.initialize(initSettings);
  }

  void _registrarListeners() {
    if (_listenersRegistrados) return;
    _listenersRegistrados = true;

    // Token rotacionado pelo FCM: regrava para o usuário logado no momento.
    _tokenRefreshSub = _fcm.onTokenRefresh.listen((token) {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      _gravarToken(user.uid, token).catchError((e) {
        debugPrint('FCM: falha ao gravar token renovado: $e');
      });
    }, onError: (e) {
      debugPrint('FCM: erro no onTokenRefresh: $e');
    });

    // Push com o app aberto (foreground): o sistema não mostra banner, então
    // exibimos uma notificação local.
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      final notificacao = message.notification;
      if (notificacao != null && notificacao.title != null) {
        _exibirNotificacaoLocal(
          titulo: notificacao.title!,
          corpo: notificacao.body ?? '',
        );
      }
    }, onError: (e) {
      debugPrint('FCM: erro no onMessage: $e');
    });
  }

  /// Encerra o listener de refresh (não usado no fluxo normal do app).
  void dispose() {
    _tokenRefreshSub?.cancel();
    _tokenRefreshSub = null;
    _listenersRegistrados = false;
  }

  /// Exibe uma notificação local
  Future<void> _exibirNotificacaoLocal({
    required String titulo,
    required String corpo,
  }) async {
    const AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
      'chat_os_channel',
      'Notificações de Chat',
      channelDescription: 'Mensagens enviadas nas Ordens de Serviço',
      importance: Importance.max,
      priority: Priority.high,
      showWhen: true,
    );

    const NotificationDetails notificationDetails =
        NotificationDetails(android: androidDetails);

    await _localNotifications.show(
      DateTime.now().millisecondsSinceEpoch ~/ 1000,
      titulo,
      corpo,
      notificationDetails,
    );
  }
}
