// lib/main.dart

import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:syncfusion_flutter_core/core.dart';

import 'firebase_options.dart'; // Gerado pelo FlutterFire CLI
import 'modules/geopdf/services/geopdf_session.dart';
import 'modules/geopdf/services/incoming_file_router.dart';
import 'modules/geopdf/services/incoming_file_service.dart';
import 'modules/geopdf/services/pending_import_store.dart';
import 'screens/login_page.dart'; // Verifique se o caminho está correto
import 'screens/painel_page.dart'; // Verifique se o caminho está correto
import 'screens/os_chat.dart'; // Verifique se o caminho está correto
import 'services/fcm_service.dart'; // Verifique se o caminho está correto
import 'services/notification_service.dart'; // Novo serviço de notificações

/// Chave global para navegação fora do contexto de widgets
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

/// Chave global do ScaffoldMessenger — permite snackbars fora da árvore de
/// widgets (ex.: roteamento de arquivos abertos pelo "Abrir com" do sistema).
final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

/// Handler para mensagens recebidas em background
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // Garante que os bindings do Flutter estejam inicializados.
  WidgetsFlutterBinding.ensureInitialized();

  // Inicializa o Firebase para o handler de background.
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    // Firebase pode já estar inicializado se outro handler de background rodou antes.
    debugPrint('Firebase já inicializado em background handler');
  }

  // Processar mensagem em background
  debugPrint('Mensagem recebida em background: ${message.messageId}');
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Configurar licença do Syncfusion ANTES de qualquer uso
  SyncfusionLicense.registerLicense('Ngo9BigBOggjHTQxAR8/V1NBaF5cXmZCf1FpRmJGdld5fUVHYVZUTXxaS00DNHVRdkdmWXpceHVdRmZdU0dwXkRWYUw=');

  // Inicializa o Firebase para o app principal
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    debugPrint('Erro ao inicializar Firebase: $e');
  }

  // Registra o handler para mensagens FCM em background.
  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  // Escopo de usuário do módulo GeoPDF (separação de mapas por uid). O uid do
  // FirebaseAuth persiste localmente — funciona offline após 1º login.
  GeoPdfSession.uidResolver = () => FirebaseAuth.instance.currentUser?.uid;

  runApp(const AgroGeoApp());
}

class AgroGeoApp extends StatefulWidget {
  const AgroGeoApp({super.key});

  @override
  State<AgroGeoApp> createState() => _AgroGeoAppState();
}

class _AgroGeoAppState extends State<AgroGeoApp> {
  final NotificationService _notificationService = NotificationService();
  final FCMService _fcmService = FCMService();
  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<User?>? _pendingImportSubscription;
  IncomingFileRouter? _incomingRouter;
  bool _retomadaEmAndamento = false;

  @override
  void initState() {
    super.initState();

    // Inicializar serviços
    _initializeServices();

    // Configurar callback de navegação para notificações
    NotificationNavigator.setNavigationCallback(_navigateToOS);

    // Listener para mensagens FCM recebidas em primeiro plano
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      debugPrint(
          'Mensagem FCM recebida em foreground: ${message.notification?.title}');

      // O NotificationService já vai lidar com notificações locais
      // Este listener é útil se você receber notificações de outras fontes
    });

    // Listener para quando o usuário toca em uma notificação FCM
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      final osId = message.data['osId'];
      if (osId != null) {
        _navigateToOS(osId);
      }
    });

    // Verificar se o app foi aberto por uma notificação
    _checkInitialMessage();

    // Arquivos abertos pelo "Abrir com" do sistema (PDF/KML).
    _setupIncomingFiles();
  }

  /// Liga o roteamento de arquivos recebidos do sistema (cold + warm start).
  void _setupIncomingFiles() {
    final router = IncomingFileRouter(
      navigatorKey: navigatorKey,
      messengerKey: scaffoldMessengerKey,
    );
    _incomingRouter = router;
    // Warm start: app já aberto recebe um novo arquivo.
    IncomingFileService.init(router.handle);
    // Cold start: arquivo que abriu o app. Espera o primeiro frame + um curto
    // intervalo para o Navigator estar pronto.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future.delayed(const Duration(milliseconds: 600));
      final path = await IncomingFileService.getInitialFile();
      if (path != null && path.isNotEmpty) {
        router.handle(path);
      }
    });

    // Retomada de importação pendente (arquivo recebido com o app deslogado):
    // dispara quando há usuário logado — inclusive no cold start já logado.
    _pendingImportSubscription =
        FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user != null) {
        _retomarImportacaoPendente();
      }
    });
  }

  /// Consome a pendência UMA única vez e roteia o arquivo preservado. Se a
  /// importação falhar, devolve a pendência para tentar na próxima abertura.
  Future<void> _retomarImportacaoPendente() async {
    if (_retomadaEmAndamento) return;
    _retomadaEmAndamento = true;
    try {
      final pendencia = await PendingImportStore.consume();
      if (pendencia == null) return;

      // Espera o Navigator/Scaffold globais ficarem prontos.
      await Future.delayed(const Duration(milliseconds: 900));

      // O router devolve o DESFECHO (ele mostra o erro em snackbar, mas não
      // lança): true = definitivo (pode apagar); false = falha recuperável.
      bool resolvido = false;
      try {
        resolvido = await _incomingRouter?.handle(
              pendencia.storedPath,
              originalName: pendencia.originalName,
            ) ??
            false;
      } catch (e) {
        debugPrint('Retomada de importação falhou: $e');
      }

      if (resolvido) {
        await PendingImportStore.cleanupFile(pendencia);
      } else {
        debugPrint('Retomada não concluída — devolvendo pendência.');
        await PendingImportStore.stash(
          File(pendencia.storedPath),
          originalName: pendencia.originalName,
        );
        // O stash copia o arquivo; remove a cópia antiga para não acumular.
        await PendingImportStore.cleanupFile(pendencia);
      }
    } finally {
      _retomadaEmAndamento = false;
    }
  }

  Future<void> _initializeServices() async {
    try {
      // Inicializar FCM Service (para tokens e permissões)
      await _fcmService.inicializarNotificacoes();

      // Aguardar um pouco para garantir que o usuário esteja autenticado
      await Future.delayed(const Duration(seconds: 1));

      // Inicializar Notification Service (para monitorar mensagens)
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        await user.getIdToken(true);
        await _notificationService.initialize();
        debugPrint('Serviços de notificação inicializados com sucesso');
      } else {
        // Se não houver usuário, aguarda o token ficar disponível após o login.
        _authSubscription?.cancel();
        _authSubscription = FirebaseAuth.instance.idTokenChanges().listen((user) async {
          if (user != null && mounted) {
            await user.getIdToken(true);
            // O app iniciou DESLOGADO: o salvarToken da inicialização foi
            // no-op. Grava o token FCM agora que há uid.
            await _fcmService.salvarToken();
            await _notificationService.initialize();
            debugPrint('Serviços de notificação inicializados após login');
          }
        });
      }
    } catch (e) {
      debugPrint('Erro ao inicializar serviços: $e');
    }
  }

  Future<void> _checkInitialMessage() async {
    // Verificar se o app foi aberto através de uma notificação
    RemoteMessage? initialMessage =
        await FirebaseMessaging.instance.getInitialMessage();

    if (initialMessage != null) {
      final osId = initialMessage.data['osId'];
      if (osId != null) {
        // Aguardar um pouco para garantir que o app esteja pronto
        await Future.delayed(const Duration(seconds: 2));
        _navigateToOS(osId);
      }
    }
  }

  // Função para navegar para uma OS específica
  void _navigateToOS(String osId) async {
    try {
      debugPrint('Navegando para OS: $osId');

      // Buscar dados da OS
      final osDoc = await FirebaseFirestore.instance
          .collection('ordensServico')
          .doc(osId)
          .get();

      if (osDoc.exists && mounted) {
        final osData = osDoc.data()!;

        // Usar o navigatorKey para navegação global
        navigatorKey.currentState?.push(
          MaterialPageRoute(
            builder: (_) => OsChatScreen(
              osId: osId,
              osTitle:
                  '${osData['tipoServico'] ?? 'OS'} - ${osData['fazenda'] ?? ''}',
              clienteNome: osData['nomeCliente'] ?? 'Cliente',
              nomeFazenda: osData['fazenda'] ?? 'Fazenda',
            ),
          ),
        );
      } else {
        debugPrint('OS não encontrada: $osId');
      }
    } catch (e) {
      debugPrint('Erro ao navegar para OS: $e');
    }
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _pendingImportSubscription?.cancel();
    _notificationService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AGROGEO BRASIL',
      navigatorKey: navigatorKey,
      scaffoldMessengerKey: scaffoldMessengerKey,
      theme: ThemeData(
        primarySwatch: Colors.green,
        scaffoldBackgroundColor: const Color(0xFFF0FFF0),
        visualDensity: VisualDensity.adaptivePlatformDensity,
        textTheme: const TextTheme(
          displayLarge: TextStyle(
            fontSize: 48.0,
            fontWeight: FontWeight.bold,
            color: Colors.green,
          ),
          titleLarge: TextStyle(
            fontSize: 24.0,
            fontWeight: FontWeight.bold,
            color: Colors.black87,
          ),
          bodyMedium: TextStyle(fontSize: 16.0),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.green,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 15),
            textStyle: const TextStyle(fontSize: 18),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: Colors.green, width: 2),
          ),
          labelStyle: const TextStyle(color: Colors.black54),
          hintStyle: const TextStyle(color: Colors.black38),
        ),
        appBarTheme: const AppBarTheme(
          elevation: 0,
          backgroundColor: Colors.white,
          iconTheme: IconThemeData(color: Colors.black87),
          titleTextStyle: TextStyle(
            color: Colors.black87,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        cardTheme: CardThemeData(
          elevation: 2,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      home: const AuthWrapper(),
      debugShowCheckedModeBanner: false,
    );
  }
}

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  String? _ultimoUidPreparado;
  Future<void>? _prepararSessaoFuture;

  Future<void> _prepararSessao(User user) {
    if (_ultimoUidPreparado == user.uid && _prepararSessaoFuture != null) {
      return _prepararSessaoFuture!;
    }

    _ultimoUidPreparado = user.uid;
    _prepararSessaoFuture = () async {
      // Força atualização do token logo após o login.
      // Isso evita abrir o Painel antes das permissões/claims estarem disponíveis
      // para Firestore, Storage e serviços que dependem do usuário autenticado.
      //
      // OFFLINE: reload/getIdToken exigem rede. Usuário que JÁ autenticou e
      // reabre o app sem internet NÃO pode ficar preso na tela de erro — a
      // sessão local persistida vale (GeoPDF é offline; Firestore usa cache;
      // as regras continuam valendo no servidor quando a rede voltar).
      try {
        await user.reload();
        final usuarioAtual = FirebaseAuth.instance.currentUser;
        if (usuarioAtual == null) return;
        await usuarioAtual.getIdToken(true);
        await usuarioAtual.getIdTokenResult(true);
      } on FirebaseAuthException catch (e) {
        if (e.code == 'network-request-failed' || e.code == 'unknown') {
          debugPrint('Sessão: sem rede para renovar token — seguindo offline.');
          return;
        }
        rethrow;
      } catch (e) {
        // Falha de plataforma/rede (ex.: PlatformException de conectividade):
        // segue com a sessão local em vez de bloquear a reabertura.
        debugPrint('Sessão: falha não-fatal ao renovar token ($e) — seguindo.');
        return;
      }
    }();

    return _prepararSessaoFuture!;
  }

  Widget _loadingAuth() {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(Colors.green),
            ),
            SizedBox(height: 20),
            Text(
              'Carregando seus dados...',
              style: TextStyle(
                fontSize: 16,
                color: Colors.grey,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      // idTokenChanges é melhor que authStateChanges aqui, porque também reage
      // quando o token/claims do Firebase é atualizado.
      stream: FirebaseAuth.instance.idTokenChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return _loadingAuth();
        }

        final user = snapshot.data;
        if (user == null) {
          _ultimoUidPreparado = null;
          _prepararSessaoFuture = null;
          return const LoginPage();
        }

        return FutureBuilder<void>(
          future: _prepararSessao(user),
          builder: (context, preparacaoSnapshot) {
            if (preparacaoSnapshot.connectionState != ConnectionState.done) {
              return _loadingAuth();
            }

            if (preparacaoSnapshot.hasError) {
              return Scaffold(
                body: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.error_outline,
                          color: Colors.red,
                          size: 54,
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Não foi possível preparar sua sessão.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${preparacaoSnapshot.error}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.black54),
                        ),
                        const SizedBox(height: 20),
                        ElevatedButton(
                          onPressed: () {
                            setState(() {
                              _prepararSessaoFuture = null;
                              _ultimoUidPreparado = null;
                            });
                          },
                          child: const Text('Tentar novamente'),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            return const PainelPage();
          },
        );
      },
    );
  }
}
