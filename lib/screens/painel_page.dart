// lib/screens/painel_page.dart
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'dart:developer' as developer;

import 'fazenda_departamentos_page.dart';
import 'notifications_panel.dart';
import 'login_page.dart'; // 🔥 IMPORTANTE: Adicionar este import
import 'gestor_fazendas_page.dart';
import 'gestor_acertos_page.dart';
import 'minhas_fazendas_page.dart';
import 'solicitar_analise_page.dart';
import '../services/acesso_usuario_service.dart';
import '../services/fcm_service.dart';
import '../services/notification_service.dart';
import '../modules/geopdf/screens/geopdf_list_page.dart';

// --- Placeholder Model (Use your actual Imovel model) ---
class Imovel {
  final String id;
  final String nomeFazenda;

  Imovel({required this.id, required this.nomeFazenda});

  factory Imovel.fromFirestore(DocumentSnapshot doc) {
    Map data = doc.data() as Map<String, dynamic>;
    return Imovel(
      id: doc.id,
      nomeFazenda: data['nomeFazenda'] ?? 'Nome Indisponível',
    );
  }
}
// --- End Placeholder Model ---

class PainelPage extends StatefulWidget {
  const PainelPage({super.key});

  @override
  State<PainelPage> createState() => _PainelPageState();
}

// 🔥 CORREÇÃO CRÍTICA: Adicionar WidgetsBindingObserver
class _PainelPageState extends State<PainelPage> with WidgetsBindingObserver {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  String _displayUserName = "";
  String? _fullUserName;
  Stream<List<Imovel>>? _fazendasStream;
  bool _isLoading = true;
  bool _isLoggingOut = false; // 🔥 NOVO: Flag para prevenir múltiplos logouts

  // 🔥 GESTOR: se true, o painel mostra a home de gestor — "Minhas fazendas"
  // (só quando ele também é dono), "Fazendas vinculadas" e "Acertos do gestor".
  bool _isGestor = false;
  String _clienteDocId = "";

  // 🌱 VISITANTE: conta criada pelo próprio usuário no app (autocadastro),
  // sem cadastro em `clientes`. A home vira: Mapas de Campo (botão acima) +
  // solicitar análise + WhatsApp — sem lista de fazendas/O.S.
  bool _isVisitante = false;

  // 🔥 GESTOR HÍBRIDO: true quando o usuário logado é DONO de algo —
  // fazenda cadastrada (fazendas.clienteUid == uid) OU O.S. própria
  // (ordensServico.clienteUid == uid). Controla o card "Minhas fazendas".
  bool _temFazendasProprias = false;

  @override
  void initState() {
    super.initState();
    
    // 🔥 CRÍTICO: Adicionar observer do ciclo de vida
    WidgetsBinding.instance.addObserver(this);
    developer.log('🔄 Observer do ciclo de vida adicionado', name: 'PainelPage');
    
    _loadUserDataAndSetupStream();
  }

  // 🔥 NOVO: Método que detecta quando o app volta do background
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    
    developer.log('🔄 Estado do app mudou: $state', name: 'PainelPage');
    
    switch (state) {
      case AppLifecycleState.resumed:
        // 🔥 App voltou para primeiro plano
        developer.log('✅ PAINEL RESUMED - recarregando dados', name: 'PainelPage');
        _onAppResumed();
        break;
        
      case AppLifecycleState.paused:
        developer.log('⏸️ PAINEL PAUSED', name: 'PainelPage');
        break;
        
      case AppLifecycleState.inactive:
        developer.log('🔸 PAINEL INACTIVE', name: 'PainelPage');
        break;
        
      case AppLifecycleState.detached:
        developer.log('🔻 PAINEL DETACHED', name: 'PainelPage');
        break;
        
      case AppLifecycleState.hidden:
        developer.log('👻 PAINEL HIDDEN', name: 'PainelPage');
        break;
    }
  }

  // 🔥 NOVO: Chamado quando app volta do background
  Future<void> _onAppResumed() async {
    try {
      developer.log('🔄 Recarregando dados do painel...', name: 'PainelPage');
      
      // Verifica se o usuário ainda está autenticado
      final user = _auth.currentUser;
      if (user == null) {
        developer.log('⚠️ Usuário desautenticado', name: 'PainelPage');
        // Não precisa navegar - AuthWrapper vai fazer isso automaticamente
        return;
      }
      
      // Recarrega os dados do usuário
      await _loadUserDataAndSetupStream();
      
      developer.log('✅ Dados do painel recarregados', name: 'PainelPage');
    } catch (e) {
      developer.log('⚠️ Erro ao recarregar dados: $e', name: 'PainelPage');
    }
  }

  Future<void> _loadUserDataAndSetupStream() async {
    developer.log("Iniciando carregamento de dados...", name: "PainelPage");
    try {
      final prefs = await SharedPreferences.getInstance();

      // 🔥 SEMPRE re-resolve o contexto do usuário ATUAL (não confia em cache de
      // sessão anterior). Isso garante detecção de gestor a cada abertura e
      // corrige nome/uid antigos que possam estar no SharedPreferences.
      final uid = _auth.currentUser?.uid;
      if (uid != null) {
        try {
          final dados = await AcessoUsuarioService.resolverAcesso(uid);
          await AcessoUsuarioService.salvar(dados);
          _isGestor = dados.isGestor;
          _isVisitante = dados.isVisitante;
          _clienteDocId = dados.clienteDocId;
          _fullUserName = dados.clienteNome;
        } catch (e) {
          developer.log('Erro ao resolver acesso: $e', name: 'PainelPage');
          _isGestor = prefs.getBool('isGestor') ?? false;
          _isVisitante = prefs.getBool('isVisitante') ?? false;
          _clienteDocId = prefs.getString('clienteDocId') ?? '';
          _fullUserName = prefs.getString('clienteNome');
        }
      } else {
        _isGestor = prefs.getBool('isGestor') ?? false;
        _isVisitante = prefs.getBool('isVisitante') ?? false;
        _clienteDocId = prefs.getString('clienteDocId') ?? '';
        _fullUserName = prefs.getString('clienteNome');
      }
      _displayUserName = _fullUserName?.split(' ').first ?? "Cliente";

      developer.log(
        'PAINEL _isGestor=$_isGestor _clienteDocId=$_clienteDocId '
        '_fullUserName=$_fullUserName '
        'modoAcesso=${prefs.getString('modoAcesso')}',
        name: 'PainelPage',
      );

      // 🔥 GESTOR HÍBRIDO: decide o card "Minhas fazendas". NÃO depende só da
      // coleção fazendas — pode existir O.S. própria sem cadastro de fazenda
      // (ou cadastro sem clienteUid preenchido).
      _temFazendasProprias = false;
      if (_isGestor && uid != null) {
        _temFazendasProprias = await _verificarSeTemFazendasProprias(uid);
        developer.log('PAINEL temFazendasProprias=$_temFazendasProprias',
            name: 'PainelPage');
      }

      // Reinicia o serviço de notificação para o usuário ATUAL (evita listeners
      // do usuário anterior e nome antigo nos logs).
      try {
        await NotificationService().ensureForCurrentUser();
      } catch (e) {
        developer.log('Erro ao reiniciar NotificationService: $e',
            name: 'PainelPage');
      }

      developer.log("Nome completo carregado para query: $_fullUserName",
          name: "PainelPage");
      developer.log("Nome para exibição: $_displayUserName",
          name: "PainelPage");

      if (_fullUserName != null && _fullUserName!.isNotEmpty) {
        developer.log(
            "Configurando stream para coleção principal 'fazendas' onde 'cliente' == $_fullUserName",
            name: "PainelPage");

        // Configurar o stream — filtra pelo dono (clienteUid == uid).
        // (_fullUserName é usado só para exibição/saudação, não na query.)
        _fazendasStream = _firestore
            .collection('fazendas')
            .where('clienteUid',
                isEqualTo: FirebaseAuth.instance.currentUser?.uid)
            .snapshots()
            .map((snapshot) {
          developer.log(
              "Recebido snapshot da coleção 'fazendas'. Docs: ${snapshot.docs.length}",
              name: "PainelPage");
          return snapshot.docs.map((doc) => Imovel.fromFirestore(doc)).toList();
        });

        if (mounted) {
          setState(() {
            _isLoading = false;
          });
        }
      } else {
        developer.log(
            "Nome completo do cliente nulo ou vazio. Nenhuma fazenda será carregada.",
            name: "PainelPage");
        _displayUserName = "Visitante";
        _fazendasStream = Stream.value([]);

        if (mounted) {
          setState(() {
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      developer.log(
          "Erro ao carregar dados do SharedPreferences ou configurar stream: $e",
          name: "PainelPage");
      _displayUserName = "Erro";
      _fazendasStream = Stream.value([]);

      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  // 🔥 GESTOR HÍBRIDO: o usuário é DONO de algo? Consulta as DUAS fontes com
  // limit(1) (barato): fazenda cadastrada com clienteUid == uid OU O.S. com
  // clienteUid == uid. Ambas as queries são permitidas pelas regras (leitura
  // do dono). Qualquer erro => false (o card só não aparece; nada quebra).
  Future<bool> _verificarSeTemFazendasProprias(String uid) async {
    try {
      final fazendasSnap = await _firestore
          .collection('fazendas')
          .where('clienteUid', isEqualTo: uid)
          .limit(1)
          .get();
      if (fazendasSnap.docs.isNotEmpty) return true;

      final osSnap = await _firestore
          .collection('ordensServico')
          .where('clienteUid', isEqualTo: uid)
          .limit(1)
          .get();
      return osSnap.docs.isNotEmpty;
    } catch (e) {
      developer.log('Erro ao verificar fazendas próprias: $e',
          name: 'PainelPage');
      return false;
    }
  }

  // 🔥 FUNÇÃO DE LOGOUT CORRIGIDA
  Future<void> _logout() async {
    // 🔥 CRÍTICO: Prevenir múltiplas execuções
    if (_isLoggingOut) {
      developer.log("⚠️ Logout já em andamento, ignorando...", name: "PainelPage");
      return;
    }
    
    setState(() {
      _isLoggingOut = true;
    });
    
    developer.log("🔴 Iniciando logout...", name: "PainelPage");
    
    try {
      // 1. Limpar dados locais
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('clienteDocId');
      await prefs.remove('clienteNome');
      await prefs.remove('clienteUid');
      await prefs.remove('isGestor');
      await prefs.remove('isVisitante');
      await prefs.remove('modoAcesso');
      await prefs.remove('gestorId');

      // Para os listeners de notificação do usuário que está saindo.
      NotificationService().dispose();

      developer.log("✅ Dados locais limpos", name: "PainelPage");

      // 2. Desassociar o token FCM do usuário que está saindo (best-effort,
      // com timeout interno — não bloqueia logout offline).
      await FCMService().removerTokenAtual();

      // 3. Fazer logout do Firebase
      await _auth.signOut();
      
      developer.log("✅ Logout do Firebase bem-sucedido", name: "PainelPage");
      
      // 🔥 3. SOLUÇÃO: Navegar explicitamente para LoginPage e limpar pilha
      if (mounted) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (context) => const LoginPage()),
          (Route<dynamic> route) => false, // Remove todas as rotas anteriores
        );
        developer.log("✅ Navegação para LoginPage concluída", name: "PainelPage");
      }
      
    } catch (e) {
      developer.log("❌ Erro ao fazer logout: $e", name: "PainelPage");
      
      // Resetar flag em caso de erro
      if (mounted) {
        setState(() {
          _isLoggingOut = false;
        });
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erro ao sair: ${e.toString()}'),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    // 🔥 IMPORTANTE: Remover observer ao descartar o widget
    WidgetsBinding.instance.removeObserver(this);
    developer.log('🔄 Observer do ciclo de vida removido', name: 'PainelPage');
    super.dispose();
  }

  // 🔥 GESTOR: home com três caminhos — minhas fazendas (quando o gestor
  // também é DONO de fazendas), fazendas vinculadas e acertos.
  Widget _buildGestorHome() {
    const Color agrogeoGreen = Color(0xFF388E3C);
    final String nomeGestor = _fullUserName ?? 'Gestor';

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: agrogeoGreen.withOpacity(0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: agrogeoGreen.withOpacity(0.25)),
            ),
            child: Row(
              children: [
                const Icon(Icons.supervisor_account, color: agrogeoGreen),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Modo Gestor — você acompanha as O.S. vinculadas a você, de vários proprietários.',
                    style: TextStyle(fontSize: 14, color: Colors.grey[800]),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          // 🔥 GESTOR HÍBRIDO (dono + gestor): o modo gestor substitui a lista
          // de fazendas do painel, então este card devolve o acesso ao que é
          // PRÓPRIO (fluxo normal de cliente). Aparece quando o usuário é DONO
          // de algo: fazenda cadastrada OU O.S. própria (clienteUid == uid) —
          // ver _verificarSeTemFazendasProprias. Gestor "puro" vê a home
          // exatamente como antes.
          if (_temFazendasProprias) ...[
            _buildGestorCard(
              icon: Icons.home_work,
              titulo: 'Minhas fazendas',
              subtitulo: 'Suas fazendas e O.S. como proprietário.',
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => MinhasFazendasPage(
                      nomeCliente: _fullUserName ?? '',
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 16),
          ],
          _buildGestorCard(
            icon: Icons.agriculture,
            titulo: 'Fazendas vinculadas',
            subtitulo: 'Fazendas de outros proprietários sob sua gestão.',
            onTap: () {
              if (_clienteDocId.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Cadastro de gestor não encontrado.')),
                );
                return;
              }
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => GestorFazendasPage(
                    gestorId: _clienteDocId,
                    nomeGestor: nomeGestor,
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 16),
          _buildGestorCard(
            icon: Icons.account_balance_wallet,
            titulo: 'Acertos do gestor',
            subtitulo: 'Totais contratados, pagos e pendentes em tempo real.',
            onTap: () {
              if (_clienteDocId.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Cadastro de gestor não encontrado.')),
                );
                return;
              }
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => GestorAcertosPage(
                    gestorId: _clienteDocId,
                    nomeGestor: nomeGestor,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildGestorCard({
    required IconData icon,
    required String titulo,
    required String subtitulo,
    required VoidCallback onTap,
  }) {
    const Color agrogeoGreen = Color(0xFF388E3C);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      elevation: 4,
      shadowColor: Colors.black.withOpacity(0.15),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: agrogeoGreen.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: agrogeoGreen, size: 30),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo,
                        style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF2E7D32))),
                    const SizedBox(height: 4),
                    Text(subtitulo,
                        style: TextStyle(fontSize: 13, color: Colors.grey[600])),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: Colors.grey[400]),
            ],
          ),
        ),
      ),
    );
  }

  // 🌱 VISITANTE: home sem fazendas/O.S. — os cards reutilizam o visual do
  // gestor (_buildGestorCard). O botão "Mapas de Campo" já fica acima, fora
  // desta seção, e funciona offline.
  Widget _buildVisitanteHome() {
    const Color agrogeoGreen = Color(0xFF388E3C);

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: agrogeoGreen.withOpacity(0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: agrogeoGreen.withOpacity(0.25)),
            ),
            child: Row(
              children: [
                const Icon(Icons.explore, color: agrogeoGreen),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Use os Mapas de Campo acima: importe seus GeoPDFs e '
                    'navegue offline com GPS. Quando você virar cliente '
                    'AGROGEO, suas fazendas e O.S. aparecem aqui.',
                    style: TextStyle(fontSize: 14, color: Colors.grey[800]),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _buildGestorCard(
            icon: Icons.travel_explore,
            titulo: 'Solicitar análise gratuita',
            subtitulo: 'Descubra o que existe sobre o seu imóvel nos órgãos '
                'oficiais — CAR, CCIR, ITR, SIGEF e mais.',
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const SolicitarAnalisePage(),
                ),
              );
            },
          ),
          const SizedBox(height: 16),
          _buildGestorCard(
            icon: Icons.chat,
            titulo: 'Falar com a AGROGEO',
            subtitulo: 'Atendimento direto pelo WhatsApp.',
            onTap: _abrirWhatsAppPainel,
          ),
        ],
      ),
    );
  }

  // Mesmo número/mensagem do contato do login (_openWhatsApp).
  Future<void> _abrirWhatsAppPainel() async {
    const phoneNumber = '5593984144452'; // (93) 98414-4452
    const message =
        'Olá! Gostaria de saber mais sobre os serviços da Agrogeo Brasil.';
    final url = Uri.parse(
        'https://wa.me/$phoneNumber?text=${Uri.encodeComponent(message)}');
    try {
      if (await canLaunchUrl(url)) {
        await launchUrl(url, mode: LaunchMode.externalApplication);
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não foi possível abrir o WhatsApp')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao abrir WhatsApp: $e')),
        );
      }
    }
  }

  // 🗺️ Botão "Mapas de Campo" do painel — mesmo nome/ícone do botão da tela
  // da fazenda, abrindo a MESMA GeoPdfListPage (uma única lista de mapas).
  Widget _buildMapasDeCampoButton() {
    const Color agrogeoGreen = Color(0xFF388E3C);
    return ElevatedButton.icon(
      icon: const Icon(Icons.map, color: Colors.white, size: 24),
      label: const Text(
        'Mapas de Campo',
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: agrogeoGreen,
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 14),
        minimumSize: const Size.fromHeight(48),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        elevation: 4,
        shadowColor: Colors.black.withOpacity(0.3),
      ),
      onPressed: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => const GeoPdfListPage()),
        );
      },
    );
  }

  void _navegarParaFazendaDepartamentos(String nomeFazenda) {
    if (_fullUserName == null) {
      developer.log(
          "Erro: Nome completo do cliente não disponível para navegação.",
          name: "PainelPage");
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Erro: dados do cliente não disponíveis.')),
      );
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => FazendaDepartamentosPage(
          nomeFazenda: nomeFazenda,
          nomeCliente: _fullUserName!,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const Color agrogeoGreen = Color(0xFF4CAF50);
    const Color brasilYellow = Color(0xFFFFEB3B);
    const Color cardBackground = Colors.white;
    const Color textColor = Colors.black87;
    const Color topGradientColor = Color(0xFFE8F5E9);
    const Color bottomGradientColor = Color(0xFFFFFFFF);
    const Color plantColor = Color(0xFF66BB6A);

    return Scaffold(
      backgroundColor: topGradientColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(''),
        actions: [
          StreamBuilder<QuerySnapshot>(
            stream: _firestore
                .collection('mensagens')
                .where('clienteUid',
                    isEqualTo: FirebaseAuth.instance.currentUser?.uid)
                .where('lida', isEqualTo: false)
                .snapshots(),
            builder: (context, snapshot) {
              final unreadCount = snapshot.hasData ? snapshot.data!.docs.length : 0;

              return Stack(
                alignment: Alignment.center,
                children: [
                  IconButton(
                    icon: const Icon(Icons.notifications_outlined,
                        color: agrogeoGreen),
                    tooltip: 'Notificações',
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const NotificationsPanel(),
                        ),
                      );
                    },
                  ),
                  if (unreadCount > 0)
                    Positioned(
                      right: 8,
                      top: 8,
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: Colors.red,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        constraints: const BoxConstraints(
                          minWidth: 16,
                          minHeight: 16,
                        ),
                        child: Text(
                          unreadCount > 99 ? '99+' : '$unreadCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          // 🔥 BOTÃO DE LOGOUT CORRIGIDO
          IconButton(
            icon: _isLoggingOut 
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(agrogeoGreen),
                    ),
                  )
                : const Icon(Icons.logout, color: agrogeoGreen),
            tooltip: 'Sair',
            onPressed: _isLoggingOut ? null : _logout, // 🔥 Desabilita se já está fazendo logout
          ),
        ],
      ),
      extendBodyBehindAppBar: true,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [topGradientColor, bottomGradientColor],
            stops: [0.0, 0.6],
          ),
        ),
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(
                    top: 20.0, bottom: 20.0, left: 20.0, right: 20.0),
                child: Column(
                  children: [
                    RichText(
                      textAlign: TextAlign.center,
                      text: const TextSpan(
                        style: TextStyle(
                            fontSize: 40,
                            fontWeight: FontWeight.bold,
                            height: 1.1),
                        children: [
                          TextSpan(
                              text: 'AGROGEO\n',
                              style: TextStyle(color: agrogeoGreen)),
                          TextSpan(
                              text: 'BRASIL',
                              style: TextStyle(color: brasilYellow)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    _isLoading
                        ? const CircularProgressIndicator(color: agrogeoGreen)
                        : Text(
                            'Bem-vindo, $_displayUserName',
                            style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w500,
                                color: textColor),
                          ),
                  ],
                ),
              ),
              // 🗺️ MAPAS DE CAMPO (GeoPDF offline): acesso direto do painel,
              // SEM depender da lista de fazendas (que exige internet). Os
              // mapas importados ficam no aparelho e o GPS funciona offline,
              // então o botão fica FORA do StreamBuilder e aparece sempre —
              // inclusive durante o loading e no modo gestor. O botão dentro
              // de FazendaDepartamentosPage permanece (aditivo).
              Padding(
                padding: const EdgeInsets.fromLTRB(20.0, 0, 20.0, 14.0),
                child: _buildMapasDeCampoButton(),
              ),
              // --- Seção principal (gestor x visitante x cliente) ---
              if (_isGestor)
                Expanded(child: _buildGestorHome())
              else if (_isVisitante && !_isLoading)
                Expanded(child: _buildVisitanteHome())
              else
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20.0),
                  child: _isLoading
                      ? const Center(
                          child: CircularProgressIndicator(color: agrogeoGreen))
                      : StreamBuilder<List<Imovel>>(
                          stream: _fazendasStream,
                          builder: (context, snapshot) {
                            if (snapshot.connectionState ==
                                ConnectionState.waiting) {
                              return const Center(
                                  child: CircularProgressIndicator(
                                      color: agrogeoGreen));
                            }
                            if (snapshot.hasError) {
                              return Center(
                                  child: Text(
                                      'Erro ao carregar fazendas: ${snapshot.error}',
                                      textAlign: TextAlign.center));
                            }
                            if (!snapshot.hasData || snapshot.data!.isEmpty) {
                              return Center(
                                child: Container(
                                  padding: const EdgeInsets.all(16.0),
                                  decoration: BoxDecoration(
                                    color: cardBackground.withOpacity(0.8),
                                    borderRadius: BorderRadius.circular(12),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withOpacity(0.1),
                                        blurRadius: 8,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: const Text(
                                      'Nenhuma fazenda encontrada.',
                                      style: TextStyle(color: Colors.grey)),
                                ),
                              );
                            }

                            final fazendas = snapshot.data!;

                            return ListView.builder(
                              padding:
                                  const EdgeInsets.only(top: 10, bottom: 20),
                              itemCount: fazendas.length,
                              itemBuilder: (context, index) {
                                final fazenda = fazendas[index];
                                return Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 8.0),
                                  child: Material(
                                    color: cardBackground,
                                    borderRadius: BorderRadius.circular(30),
                                    elevation: 4.0,
                                    shadowColor: Colors.black.withOpacity(0.2),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(30),
                                      onTap: () =>
                                          _navegarParaFazendaDepartamentos(
                                              fazenda.nomeFazenda),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 16.0,
                                            horizontal: 16.0),
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Expanded(
                                              child: Text(
                                                fazenda.nomeFazenda,
                                                textAlign: TextAlign.center,
                                                style: const TextStyle(
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w500,
                                                  color: textColor,
                                                ),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                        ),
                ),
              ),
              // --- Bottom Plant Decoration ---
              Padding(
                padding: const EdgeInsets.only(top: 10.0),
                child: Icon(
                  Icons.local_florist,
                  color: plantColor.withOpacity(0.8),
                  size: 50,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
