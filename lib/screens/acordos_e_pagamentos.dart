// lib/screens/acordos_e_pagamentos.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import '../models/acesso_contexto.dart';
import '../services/financeiro_app_core.dart';

class AcordosPagamentosPage extends StatefulWidget {
  final String nomeCliente;
  final String nomeFazenda;
  final AcessoContexto acesso;

  const AcordosPagamentosPage({
    super.key,
    required this.nomeCliente,
    required this.nomeFazenda,
    this.acesso = const AcessoContexto.cliente(),
  });

  @override
  State<AcordosPagamentosPage> createState() => _AcordosPagamentosPageState();
}

enum FiltroStatus { todos, pendentes, agendados }

class _AcordosPagamentosPageState extends State<AcordosPagamentosPage>
    with SingleTickerProviderStateMixin {
  // Cores do tema AGROGEO
  static const Color agrogeoGreen = Color(0xFF388E3C);
  static const Color brasilYellow = Color(0xFFFFD600);
  static const Color backgroundGradientStart = Color(0xFFFFFFFF);
  static const Color backgroundGradientEnd = Color(0xFFE8F5E9);

  // Cores dos status
  static const Color corPago = Color(0xFF4CAF50);
  static const Color corVencido = Color(0xFFF44336);
  static const Color corAgendado = Color(0xFFFF9800);
  static const Color corPendente = Color(0xFF9E9E9E);
  static const Color corParcial = Color(0xFFFFC107);
  static const Color corACombinar = Color(0xFF607D8B);

  // Chave PIX da empresa (CNPJ)
  static const String chavePix = '41.186.605/0001-04';
  static const String nomeEmpresa = 'AGROGEO BRASIL';

  // Filtro selecionado
  FiltroStatus _filtroStatusSelecionado = FiltroStatus.todos;

  // Controller da TabBar
  late TabController _tabController;

  // Formatadores
  final NumberFormat _currencyFormat = NumberFormat.currency(
    locale: 'pt_BR',
    symbol: 'R\$',
    decimalDigits: 2,
  );
  final DateFormat _dateFormat = DateFormat('dd/MM/yyyy');

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: RichText(
          textAlign: TextAlign.center,
          text: const TextSpan(
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              height: 1.1,
            ),
            children: [
              TextSpan(text: 'AGROGEO\n', style: TextStyle(color: agrogeoGreen)),
              TextSpan(text: 'BRASIL', style: TextStyle(color: brasilYellow)),
            ],
          ),
        ),
        centerTitle: true,
        iconTheme: const IconThemeData(color: agrogeoGreen),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: agrogeoGreen,
          indicatorWeight: 3,
          labelColor: agrogeoGreen,
          unselectedLabelColor: Colors.grey[600],
          labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          tabs: const [
            Tab(text: 'Em Aberto'),
            Tab(text: 'Histórico'),
          ],
        ),
      ),
      extendBodyBehindAppBar: true,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [backgroundGradientStart, backgroundGradientEnd],
            stops: [0.0, 0.7],
          ),
        ),
        child: SafeArea(
          child: _buildBody(),
        ),
      ),
    );
  }

  Stream<QuerySnapshot> _streamOrdens() {
    if (widget.acesso.ehGestor) {
      // Filtros do gestor na PRÓPRIA query (só igualdades — sem índice novo).
      // Sem alvo válido a query usa um sentinela impossível: fail-closed.
      final alvo = widget.acesso.gestorValido
          ? widget.acesso.clienteUidAlvo!
          : '__sem_alvo__';
      return FirebaseFirestore.instance
          .collection('ordensServico')
          .where('gestorId', isEqualTo: widget.acesso.gestorId)
          .where('clienteUid', isEqualTo: alvo)
          .where('fazenda', isEqualTo: widget.nomeFazenda)
          .snapshots();
    }
    return FirebaseFirestore.instance
        .collection('ordensServico')
        .where('clienteUid', isEqualTo: FirebaseAuth.instance.currentUser?.uid)
        .where('fazenda', isEqualTo: widget.nomeFazenda)
        .snapshots();
  }

  // Defesa em profundidade no modo gestor: reaplica os filtros da query.
  // FAIL-CLOSED: sem alvo válido, nada é exibido (nunca liberar tudo).
  List<QueryDocumentSnapshot> _filtrarDocs(List<QueryDocumentSnapshot> docs) {
    if (!widget.acesso.ehGestor) return docs;
    if (!widget.acesso.gestorValido) return const [];
    final alvo = widget.acesso.clienteUidAlvo;
    return docs.where((doc) {
      final data = doc.data() as Map<String, dynamic>;
      final fazendaOk =
          (data['fazenda'] ?? '').toString() == widget.nomeFazenda;
      final donoOk = (data['clienteUid'] ?? '').toString() == alvo;
      return fazendaOk && donoOk;
    }).toList();
  }

  Widget _buildBody() {
    return StreamBuilder<QuerySnapshot>(
      stream: _streamOrdens(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
          return const Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CircularProgressIndicator(color: agrogeoGreen),
                SizedBox(height: 16),
                Text('Carregando acordos...', style: TextStyle(color: agrogeoGreen, fontSize: 16)),
              ],
            ),
          );
        }

        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.wifi_off, size: 64, color: Colors.red),
                  const SizedBox(height: 16),
                  const Text('Erro ao carregar dados', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Text('Verifique sua conexão e tente novamente.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey[600])),
                  const SizedBox(height: 24),
                  ElevatedButton.icon(
                    onPressed: () => setState(() {}),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Tentar novamente'),
                    style: ElevatedButton.styleFrom(backgroundColor: agrogeoGreen, foregroundColor: Colors.white),
                  ),
                ],
              ),
            ),
          );
        }

        final docs = _filtrarDocs(snapshot.data?.docs ?? []);

        if (docs.isEmpty) {
          return _buildEmptyState();
        }

        // Ordenar localmente por criadoEm (mais recente primeiro)
        final docsOrdenados = List<QueryDocumentSnapshot>.from(docs);
        docsOrdenados.sort((a, b) {
          final dataA = (a.data() as Map<String, dynamic>)['criadoEm'];
          final dataB = (b.data() as Map<String, dynamic>)['criadoEm'];
          if (dataA == null && dataB == null) return 0;
          if (dataA == null) return 1;
          if (dataB == null) return -1;
          if (dataA is Timestamp && dataB is Timestamp) {
            return dataB.compareTo(dataA);
          }
          return 0;
        });

        // Separar em "em aberto" e "histórico" (pagas + canceladas).
        // O.S. filha de pacote (statusPagamento "via_pacote") não tem cobrança
        // própria — a cobrança mora na O.S. pai — então fica fora da lista e
        // dos totais para não aparecer como "paga por R$ 0,00".
        final List<QueryDocumentSnapshot> docsAbertos = [];
        final List<QueryDocumentSnapshot> docsHistorico = [];
        double totalEmAtraso = 0;
        int qtdEmAtraso = 0;

        for (final doc in docsOrdenados) {
          final data = doc.data() as Map<String, dynamic>;
          if (_isFilhaDePacote(data)) continue;

          if (_isCancelada(data)) {
            docsHistorico.add(doc);
            continue;
          }

          // Vencido pela régua única do painel (parcelas vencidas, Regra C,
          // teste de pagamento posterior, piso de R$ 1,00).
          final vencido = FinanceiroAppCore.calcularVencido(data);
          if (vencido > 0) {
            totalEmAtraso += vencido;
            qtdEmAtraso++;
          }

          if (_isPagoOS(data)) {
            docsHistorico.add(doc);
          } else {
            docsAbertos.add(doc);
          }
        }

        // Resumo (canceladas e filhas de pacote ficam fora, ver _calcularResumo)
        final resumo = _calcularResumo(docsOrdenados);

        return Column(
          children: [
            // Título
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Column(
                children: [
                  const Text(
                    'Acordos e Pagamentos',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: agrogeoGreen),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    widget.nomeFazenda,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, color: Colors.grey[700], fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Conteúdo das abas. Alerta, resumo e filtros rolam junto com a
            // lista em "Em Aberto" — em celulares baixos nada fica espremido.
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildAbaEmAberto(docsAbertos, resumo, qtdEmAtraso, totalEmAtraso),
                  _buildListaOrdens(docsHistorico, aplicarFiltro: false),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  /// Aba "Em Aberto": alerta de atraso, resumo financeiro, filtros e a lista
  /// de acordos, tudo numa única área rolável.
  Widget _buildAbaEmAberto(
    List<QueryDocumentSnapshot> docs,
    Map<String, double> resumo,
    int qtdEmAtraso,
    double totalEmAtraso,
  ) {
    final docsFiltrados = _aplicarFiltroStatus(docs);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        // ALERTA DE ATRASO COM PIX (aparece automaticamente se houver atraso)
        if (qtdEmAtraso > 0) ...[
          _buildAlertaAtraso(qtdEmAtraso, totalEmAtraso),
          const SizedBox(height: 12),
        ],
        _buildResumoCard(resumo),
        const SizedBox(height: 12),
        _buildFiltroChips(docs),
        const SizedBox(height: 8),
        if (docs.isEmpty)
          Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              children: [
                Icon(Icons.check_circle_outline, size: 64, color: Colors.grey[400]),
                const SizedBox(height: 16),
                Text('Nenhum acordo em aberto!', style: TextStyle(fontSize: 16, color: Colors.grey[600])),
              ],
            ),
          )
        else if (docsFiltrados.isEmpty)
          Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              'Nenhum acordo encontrado com o filtro selecionado.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: Colors.grey[600]),
            ),
          )
        else
          ...docsFiltrados.map((doc) {
            final data = doc.data() as Map<String, dynamic>;
            return GestureDetector(
              onTap: () => _mostrarHistoricoPagamentos(data),
              child: _buildOrdemCard(data),
            );
          }),
      ],
    );
  }

  /// Alerta vermelho quando há parcelas em atraso - com PIX para copiar
  Widget _buildAlertaAtraso(int qtdEmAtraso, double totalEmAtraso) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [corVencido, corVencido.withOpacity(0.85)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: corVencido.withOpacity(0.4),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Cabeçalho do alerta
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.warning_amber_rounded, color: Colors.white, size: 28),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          qtdEmAtraso == 1 ? '1 parcela em atraso' : '$qtdEmAtraso parcelas em atraso',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Total: ${_currencyFormat.format(totalEmAtraso)}',
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.95),
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 16),

              // Mensagem
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Text(
                  'Regularize suas pendências para manter seus documentos em dia. Use o PIX abaixo para efetuar o pagamento:',
                  style: TextStyle(color: Colors.white, fontSize: 13, height: 1.4),
                ),
              ),

              const SizedBox(height: 12),

              // Box do PIX
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: agrogeoGreen.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.pix, color: agrogeoGreen, size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Chave PIX (CNPJ)',
                            style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            chavePix,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF1E1E1E),
                              letterSpacing: 0.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            nomeEmpresa,
                            style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                          ),
                        ],
                      ),
                    ),
                    ElevatedButton.icon(
                      onPressed: () => _copiarPix(),
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('Copiar'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: agrogeoGreen,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 10),

              // Lembrete
              Row(
                children: [
                  Icon(Icons.info_outline, size: 16, color: Colors.white.withOpacity(0.8)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Após o pagamento, envie o comprovante para nossa equipe.',
                      style: TextStyle(color: Colors.white.withOpacity(0.9), fontSize: 12),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Copiar PIX para área de transferência
  void _copiarPix() async {
    await Clipboard.setData(const ClipboardData(text: chavePix));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.check_circle, color: Colors.white),
            const SizedBox(width: 12),
            const Expanded(
              child: Text('Chave PIX copiada! Cole no seu app do banco.'),
            ),
          ],
        ),
        backgroundColor: agrogeoGreen,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.receipt_long_outlined, size: 80, color: Colors.grey[400]),
            const SizedBox(height: 24),
            const Text('Nenhum acordo encontrado', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: agrogeoGreen)),
            const SizedBox(height: 12),
            Text(
              'Não há ordens de serviço registradas para ${widget.nomeFazenda}.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: Colors.grey[600]),
            ),
          ],
        ),
      ),
    );
  }

  // Helpers financeiros: TODA conta sai do FinanceiroAppCore (porte fiel do
  // motor do painel) — nenhuma regra de dinheiro vive nesta tela.

  double _toDouble(dynamic value) => FinanceiroAppCore.toDouble(value);

  /// Quitada para categorização (aba Histórico / badge).
  bool _isPagoOS(Map<String, dynamic> data) =>
      FinanceiroAppCore.isPagoOS(data);

  bool _isCancelada(Map<String, dynamic> data) =>
      FinanceiroAppCore.isCancelada(data);

  bool _isFilhaDePacote(Map<String, dynamic> data) =>
      FinanceiroAppCore.isFilhaPacote(data);

  DateTime? _parseData(dynamic value) =>
      FinanceiroAppCore.criarDataLocal(value);

  Color _getCorStatus(String statusDerivado, bool emAtraso) {
    switch (statusDerivado) {
      case 'pago':
        return corPago;
      case 'agendado':
        return corAgendado;
      case 'a_combinar':
        return corACombinar;
      case 'parcial':
        return corParcial;
      default:
        return emAtraso ? corVencido : corPendente;
    }
  }

  String _getTextoBadge(
      String statusDerivado, bool emAtraso, bool pagoAVista, DateTime? proximaData) {
    switch (statusDerivado) {
      case 'pago':
        return pagoAVista ? 'PAGO À VISTA ✅' : 'PAGO ✅';
      case 'agendado':
        if (proximaData != null) {
          return 'VENCE ${_dateFormat.format(proximaData)}';
        }
        return 'AGENDADO';
      case 'a_combinar':
        return 'A COMBINAR';
      case 'parcial':
        return 'PARCIAL';
      default:
        return emAtraso ? 'ATRASADO ⚠️' : 'PENDENTE';
    }
  }

  IconData _getIconeStatus(String statusDerivado, bool emAtraso) {
    switch (statusDerivado) {
      case 'pago':
        return Icons.check_circle;
      case 'agendado':
        return Icons.schedule;
      case 'a_combinar':
        return Icons.question_answer;
      case 'parcial':
        return Icons.pie_chart;
      default:
        return emAtraso ? Icons.error : Icons.pending;
    }
  }

  Map<String, double> _calcularResumo(List<QueryDocumentSnapshot> docs) {
    double totalContratado = 0;
    double totalRecebido = 0;
    double totalPendente = 0;
    double totalAgendado = 0;
    double totalVencido = 0;
    double totalACombinar = 0;

    for (final doc in docs) {
      final data = doc.data() as Map<String, dynamic>;
      // Filha de pacote fica fora (a cobrança mora na O.S. pai, que também
      // está nesta lista).
      if (_isFilhaDePacote(data)) continue;

      // Recebido SEMPRE pelo histórico de pagamentos (fonte de verdade do
      // painel) — inclusive de canceladas: o que entrou no caixa antes do
      // cancelamento continua recebido (mesma regra do painel).
      final receita = FinanceiroAppCore.calcularReceitaOS(data);
      totalRecebido += receita;

      if (_isCancelada(data)) continue; // fora de contratado/pendente

      totalContratado += _toDouble(data['valorTotal']);
      totalVencido += FinanceiroAppCore.calcularVencido(data);

      final saldo = FinanceiroAppCore.valorReceberGravado(data);
      // Piso de pendência do painel: resíduo <= R$ 1,00 não é pendência.
      if (saldo > FinanceiroAppCore.limiarVencidoMinimo) {
        totalPendente += saldo;
        final st = FinanceiroAppCore.derivarStatusPagamento(data);
        if (st == 'agendado') totalAgendado += saldo;
        if (st == 'a_combinar') totalACombinar += saldo;
      }
    }

    return {
      'contratado': totalContratado,
      'recebido': totalRecebido,
      'pendente': totalPendente,
      'agendado': totalAgendado,
      'vencido': totalVencido,
      'a_combinar': totalACombinar,
    };
  }

  Widget _buildResumoCard(Map<String, double> resumo) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.08), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
            decoration: BoxDecoration(
              color: agrogeoGreen.withOpacity(0.1),
              borderRadius: const BorderRadius.only(topLeft: Radius.circular(16), topRight: Radius.circular(16)),
            ),
            child: Row(
              children: [
                const Icon(Icons.account_balance_wallet, color: agrogeoGreen, size: 24),
                const SizedBox(width: 12),
                const Text('Resumo Financeiro', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: agrogeoGreen)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _buildResumoLinha('Total Contratado', resumo['contratado']!, Icons.description, agrogeoGreen),
                const Divider(height: 20),
                _buildResumoLinha('Total Recebido', resumo['recebido']!, Icons.check_circle, corPago),
                if (resumo['vencido']! > 0) ...[
                  const Divider(height: 20),
                  _buildResumoLinha('Total Vencido', resumo['vencido']!, Icons.error_outline, corVencido, destaque: true),
                ],
                if (resumo['agendado']! > 0) ...[
                  const Divider(height: 20),
                  _buildResumoLinha('Total Agendado', resumo['agendado']!, Icons.schedule, corAgendado),
                ],
                if (resumo['a_combinar']! > 0) ...[
                  const Divider(height: 20),
                  _buildResumoLinha('Total a Combinar', resumo['a_combinar']!, Icons.question_answer, corACombinar),
                ],
                const Divider(height: 20),
                _buildResumoLinha('Total Pendente', resumo['pendente']!, Icons.warning, resumo['pendente']! > 0 ? corVencido : Colors.grey, destaque: resumo['pendente']! > 0),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResumoLinha(String titulo, double valor, IconData icone, Color cor, {bool destaque = false}) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: cor.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
          child: Icon(icone, color: cor, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(titulo, style: TextStyle(fontSize: 14, color: Colors.grey[700], fontWeight: FontWeight.w500))),
        Text(_currencyFormat.format(valor), style: TextStyle(fontSize: destaque ? 17 : 15, fontWeight: FontWeight.bold, color: destaque ? cor : Colors.grey[800])),
      ],
    );
  }

  Widget _buildFiltroChips(List<QueryDocumentSnapshot> docs) {
    int contar(FiltroStatus filtro) => docs
        .where((d) =>
            _passaFiltroStatus(d.data() as Map<String, dynamic>, filtro))
        .length;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _buildFiltroChip('Todos (${docs.length})', FiltroStatus.todos),
          const SizedBox(width: 8),
          _buildFiltroChip('Pendentes (${contar(FiltroStatus.pendentes)})',
              FiltroStatus.pendentes),
          const SizedBox(width: 8),
          _buildFiltroChip('Agendados (${contar(FiltroStatus.agendados)})',
              FiltroStatus.agendados),
        ],
      ),
    );
  }

  Widget _buildFiltroChip(String label, FiltroStatus filtro) {
    final bool selecionado = _filtroStatusSelecionado == filtro;
    return ChoiceChip(
      label: Text(label),
      selected: selecionado,
      onSelected: (_) => setState(() => _filtroStatusSelecionado = filtro),
      selectedColor: agrogeoGreen,
      labelStyle: TextStyle(color: selecionado ? Colors.white : agrogeoGreen, fontWeight: FontWeight.w600),
      backgroundColor: Colors.white,
      shape: StadiumBorder(side: BorderSide(color: agrogeoGreen.withOpacity(0.5))),
    );
  }

  Widget _buildListaOrdens(List<QueryDocumentSnapshot> docs, {required bool aplicarFiltro}) {
    if (docs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.check_circle_outline, size: 64, color: Colors.grey[400]),
              const SizedBox(height: 16),
              Text(
                aplicarFiltro ? 'Nenhum acordo em aberto!' : 'Nenhum histórico ainda.',
                style: TextStyle(fontSize: 16, color: Colors.grey[600]),
              ),
            ],
          ),
        ),
      );
    }

    final List<QueryDocumentSnapshot> docsFiltrados = aplicarFiltro ? _aplicarFiltroStatus(docs) : docs;

    if (docsFiltrados.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            'Nenhum acordo encontrado com o filtro selecionado.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: Colors.grey[600]),
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      itemCount: docsFiltrados.length,
      itemBuilder: (context, index) {
        final data = docsFiltrados[index].data() as Map<String, dynamic>;
        return GestureDetector(
          onTap: () => _mostrarHistoricoPagamentos(data),
          child: _buildOrdemCard(data),
        );
      },
    );
  }

  bool _passaFiltroStatus(Map<String, dynamic> data, FiltroStatus filtro) {
    // Status derivado pela régua canônica (não o gravado, que pode estar
    // defasado em relação ao histórico/datas).
    final st = FinanceiroAppCore.derivarStatusPagamento(data);
    final bool isAgendado = st == 'agendado';
    final bool isPendente = st != 'pago' && !isAgendado;

    switch (filtro) {
      case FiltroStatus.todos:
        return true;
      case FiltroStatus.pendentes:
        return isPendente;
      case FiltroStatus.agendados:
        return isAgendado;
    }
  }

  List<QueryDocumentSnapshot> _aplicarFiltroStatus(List<QueryDocumentSnapshot> docs) {
    return docs
        .where((doc) => _passaFiltroStatus(
            doc.data() as Map<String, dynamic>, _filtroStatusSelecionado))
        .toList();
  }

  Widget _buildOrdemCard(Map<String, dynamic> data) {
    final tipoServico = data['tipoServico'] ?? 'Serviço';
    final descricao = data['descricao'] ?? '';
    final valorTotal = _toDouble(data['valorTotal']);
    final pagoAVista = data['pagoAVista'] == true;
    final status = data['status'] as String? ?? '';
    final dataEmissao = _parseData(data['dataEmissao']);
    final dataConclusao = _parseData(data['dataConclusao']);

    final cancelada = _isCancelada(data);
    final isPago = _isPagoOS(data);

    // Recebido pelo histórico de pagamentos (fonte de verdade do painel).
    final totalRecebido = FinanceiroAppCore.calcularReceitaOS(data);
    // Quitada/cancelada não exibe pendência (regra única com o resumo).
    final saldoDevedor =
        (cancelada || isPago) ? 0.0 : FinanceiroAppCore.valorReceberGravado(data);

    // Em atraso pela régua única (parcelas vencidas, Regra C, pagamento
    // posterior, piso de R$ 1,00) — não mais só pela dataPrevista do doc.
    final emAtraso =
        !cancelada && FinanceiroAppCore.calcularVencido(data) > 0;
    final statusDerivado =
        cancelada ? 'cancelada' : FinanceiroAppCore.derivarStatusPagamento(data);
    // Próxima data cobrável (parcela em aberto ou dataPrevista) para exibição.
    final dataPrevista = FinanceiroAppCore.proximaDataCobravel(data);

    final corStatus =
        cancelada ? corPendente : _getCorStatus(statusDerivado, emAtraso);
    final textoBadge = cancelada
        ? 'CANCELADA'
        : _getTextoBadge(statusDerivado, emAtraso, pagoAVista, dataPrevista);
    final iconeStatus =
        cancelada ? Icons.cancel : _getIconeStatus(statusDerivado, emAtraso);

    final double percentualPago = cancelada
        ? 0.0
        : isPago
            ? 1.0
            : valorTotal > 0
                ? (totalRecebido / valorTotal).clamp(0.0, 1.0)
                : 0.0;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: emAtraso ? Border.all(color: corVencido, width: 2) : null,
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 10, offset: const Offset(0, 4))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: corStatus.withOpacity(0.1),
              borderRadius: const BorderRadius.only(topLeft: Radius.circular(14), topRight: Radius.circular(14)),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: agrogeoGreen.withOpacity(0.15), borderRadius: BorderRadius.circular(10)),
                  child: Icon(_getIconeServico(tipoServico), color: agrogeoGreen, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tipoServico, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF2E7D32))),
                      if (dataEmissao != null)
                        Text('Emissão: ${_dateFormat.format(dataEmissao)}', style: TextStyle(fontSize: 12, color: Colors.grey[600])),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: corStatus, borderRadius: BorderRadius.circular(20)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(iconeStatus, color: Colors.white, size: 14),
                      const SizedBox(width: 4),
                      Text(textoBadge, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (descricao.isNotEmpty) ...[
                  Text(descricao, style: TextStyle(fontSize: 13, color: Colors.grey[700]), maxLines: 2, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 12),
                ],

                // Valores
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.grey[50],
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.grey[200]!),
                  ),
                  child: Column(
                    children: [
                      _buildValorLinha('Valor Total', valorTotal, Icons.attach_money, agrogeoGreen),
                      const Divider(height: 14),
                      _buildValorLinha('Valor Recebido', totalRecebido, Icons.check, corPago),
                      const Divider(height: 14),
                      _buildValorLinha('Valor Pendente', saldoDevedor, Icons.pending_actions, saldoDevedor > 0 ? corStatus : Colors.grey, negrito: saldoDevedor > 0),
                      const SizedBox(height: 10),
                      // Barra de progresso
                      Row(
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: percentualPago,
                                minHeight: 8,
                                backgroundColor: Colors.grey[300],
                                valueColor: AlwaysStoppedAnimation<Color>(corPago),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text('${(percentualPago * 100).round()}%', style: TextStyle(fontSize: 13, color: Colors.grey[700], fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ],
                  ),
                ),

                // Data de vencimento
                if (dataPrevista != null && saldoDevedor > 0) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: corStatus.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: corStatus.withOpacity(0.3)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.event, size: 18, color: corStatus),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            emAtraso ? 'Venceu em ${_dateFormat.format(dataPrevista)}' : 'Vencimento: ${_dateFormat.format(dataPrevista)}',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: corStatus),
                          ),
                        ),
                        if (emAtraso)
                          TextButton(
                            onPressed: _copiarPix,
                            child: const Text('PAGAR', style: TextStyle(fontWeight: FontWeight.bold)),
                            style: TextButton.styleFrom(foregroundColor: corVencido),
                          ),
                      ],
                    ),
                  ),
                ],

                // Status concluído
                if (status.toLowerCase() == 'concluido' || status.toLowerCase() == 'finalizado' || status.toLowerCase() == 'concluída') ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(color: Colors.green.shade50, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.green.shade200)),
                    child: Row(
                      children: [
                        Icon(Icons.verified, size: 18, color: Colors.green[700]),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            dataConclusao != null ? 'Concluído em ${_dateFormat.format(dataConclusao)}' : 'Serviço concluído',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: Colors.green[700]),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // Botão para pagar se tem saldo devedor
                if (saldoDevedor > 0 && !emAtraso) ...[
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () => _mostrarDadosPagamento(saldoDevedor),
                      icon: const Icon(Icons.pix, size: 18),
                      label: const Text('Pagar com PIX'),
                      style: TextButton.styleFrom(foregroundColor: agrogeoGreen),
                    ),
                  ),
                ],

                // Dica: o toque no card abre o histórico de pagamentos
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.touch_app, size: 14, color: Colors.grey[500]),
                    const SizedBox(width: 4),
                    Text('Toque para ver os pagamentos',
                        style: TextStyle(fontSize: 11, color: Colors.grey[500])),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildValorLinha(String titulo, double valor, IconData icone, Color cor, {bool negrito = false}) {
    return Row(
      children: [
        Icon(icone, size: 18, color: cor),
        const SizedBox(width: 8),
        Expanded(child: Text(titulo, style: TextStyle(fontSize: 13, color: Colors.grey[600]))),
        Text(_currencyFormat.format(valor), style: TextStyle(fontSize: negrito ? 15 : 14, fontWeight: negrito ? FontWeight.bold : FontWeight.w600, color: negrito ? cor : Colors.grey[800])),
      ],
    );
  }

  /// Nome amigável para o tipo de lançamento gravado pelo painel no
  /// historicoPagamentos (pago_a_vista, entrada, agendado, ...).
  String _labelTipoPagamento(String? tipo) {
    switch ((tipo ?? '').toLowerCase()) {
      case 'pago_a_vista':
        return 'Pago à vista';
      case 'entrada':
        return 'Entrada';
      case 'agendado':
        return 'Parcela agendada';
      case 'parcial':
        return 'Pagamento parcial';
      case '':
        return 'Pagamento';
      default:
        return tipo!;
    }
  }

  IconData _getIconeServico(String tipoServico) {
    final tipo = tipoServico.toLowerCase();
    if (tipo.contains('car')) return Icons.forest;
    if (tipo.contains('geo') || tipo.contains('topografia')) return Icons.map;
    if (tipo.contains('pra') || tipo.contains('ambiental')) return Icons.eco;
    if (tipo.contains('itr') || tipo.contains('fiscal')) return Icons.receipt_long;
    if (tipo.contains('ccir') || tipo.contains('incra')) return Icons.description;
    if (tipo.contains('banco') || tipo.contains('credito')) return Icons.account_balance;
    if (tipo.contains('inventario') || tipo.contains('inventário')) return Icons.inventory;
    if (tipo.contains('regularizacao') || tipo.contains('regularização')) return Icons.gavel;
    return Icons.assignment;
  }

  void _mostrarHistoricoPagamentos(Map<String, dynamic> data) {
    final List<dynamic> historico = (data['historicoPagamentos'] as List<dynamic>?) ?? [];
    final tipoServico = data['tipoServico'] ?? 'Serviço';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (context) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          builder: (context, scrollController) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(2))),
                  ),
                  const SizedBox(height: 16),
                  Text('Histórico - $tipoServico', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: agrogeoGreen)),
                  const SizedBox(height: 8),
                  Text('Aqui você vê todos os pagamentos registrados.', style: TextStyle(fontSize: 13, color: Colors.grey[600])),
                  const SizedBox(height: 16),
                  if (historico.isEmpty)
                    const Expanded(
                      child: Center(
                        child: Text('Nenhum pagamento detalhado encontrado.\nQuando forem lançados, aparecerão aqui.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: Colors.grey)),
                      ),
                    )
                  else
                    Expanded(
                      child: ListView.builder(
                        controller: scrollController,
                        itemCount: historico.length,
                        itemBuilder: (context, index) {
                          final item = historico[index] as Map<String, dynamic>? ?? {};
                          final valor = _toDouble(item['valor']);
                          final tipo = _labelTipoPagamento(item['tipo']?.toString());
                          // O painel grava 'observacoes'; 'observacao' fica por
                          // compatibilidade com lançamentos antigos.
                          final observacao =
                              (item['observacoes'] ?? item['observacao'])?.toString() ?? '';
                          final dataItem = _parseData(item['data']) ?? _parseData(item['dataPagamento']);

                          return Card(
                            margin: const EdgeInsets.only(bottom: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: agrogeoGreen.withOpacity(0.1),
                                child: const Icon(Icons.payments, color: agrogeoGreen),
                              ),
                              title: Text(_currencyFormat.format(valor), style: const TextStyle(fontWeight: FontWeight.bold)),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const SizedBox(height: 2),
                                  Text(tipo, style: const TextStyle(fontSize: 13)),
                                  if (dataItem != null) Text(_dateFormat.format(dataItem), style: TextStyle(fontSize: 12, color: Colors.grey[600])),
                                  if (observacao.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(observacao, style: TextStyle(fontSize: 12, color: Colors.grey[700]))),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _mostrarDadosPagamento(double valorPendente) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(2)))),
              const SizedBox(height: 20),
              const Row(
                children: [
                  Icon(Icons.pix, color: agrogeoGreen, size: 28),
                  SizedBox(width: 12),
                  Text('Pagar com PIX', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: agrogeoGreen)),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: agrogeoGreen.withOpacity(0.1), borderRadius: BorderRadius.circular(12)),
                child: Row(
                  children: [
                    const Icon(Icons.attach_money, color: agrogeoGreen),
                    const SizedBox(width: 8),
                    Text('Valor pendente: ', style: TextStyle(color: Colors.grey[700])),
                    Text(_currencyFormat.format(valorPendente), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: agrogeoGreen)),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text('Copie a chave PIX abaixo e cole no aplicativo do seu banco:', style: TextStyle(fontSize: 14, color: Colors.grey[700])),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: Colors.grey[100], borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.grey[300]!)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Chave PIX (CNPJ)', style: TextStyle(fontSize: 12, color: Colors.grey[600])),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Expanded(child: Text(chavePix, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, letterSpacing: 0.5))),
                        IconButton(
                          onPressed: () {
                            _copiarPix();
                            Navigator.pop(context);
                          },
                          icon: const Icon(Icons.copy, color: agrogeoGreen),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(nomeEmpresa, style: TextStyle(fontSize: 13, color: Colors.grey[700])),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    _copiarPix();
                    Navigator.pop(context);
                  },
                  icon: const Icon(Icons.copy),
                  label: const Text('Copiar Chave PIX', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: agrogeoGreen,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(Icons.info_outline, size: 16, color: Colors.grey[600]),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Após o pagamento, envie o comprovante para nossa equipe.', style: TextStyle(fontSize: 12, color: Colors.grey[600]))),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}