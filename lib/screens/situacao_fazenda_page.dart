// lib/screens/situacao_fazenda_page.dart
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'dart:developer' as developer;
import '../models/acesso_contexto.dart';

/// Modelo para armazenar o status de cada setor
class SetorStatus {
  final String id;
  final String nome;
  final IconData icone;
  final String statusGeral;
  final int percentual;
  final int totalItens;
  final int concluidos;
  final List<Map<String, dynamic>> itens;

  SetorStatus({
    required this.id,
    required this.nome,
    required this.icone,
    required this.statusGeral,
    required this.percentual,
    required this.totalItens,
    required this.concluidos,
    required this.itens,
  });
}

// ============================================================================
// TELA 1: LISTA DE BOTÕES COLORIDOS POR SETOR
// ============================================================================

class SituacaoFazendaPage extends StatefulWidget {
  final String nomeCliente;
  final String nomeFazenda;
  final AcessoContexto acesso;

  const SituacaoFazendaPage({
    super.key,
    required this.nomeCliente,
    required this.nomeFazenda,
    this.acesso = const AcessoContexto.cliente(),
  });

  @override
  State<SituacaoFazendaPage> createState() => _SituacaoFazendaPageState();
}

class _SituacaoFazendaPageState extends State<SituacaoFazendaPage> {
  bool _isLoading = true;
  String? _erro;
  List<SetorStatus> _setores = [];

  static const Map<String, Map<String, dynamic>> _setorConfig = {
    'ambiental': {'nome': 'Ambiental', 'icone': Icons.eco},
    'fundiario': {'nome': 'Fundiário', 'icone': Icons.map},
    'fiscal-e-juridico': {'nome': 'Fiscal e Jurídico', 'icone': Icons.gavel},
    'bancos': {'nome': 'Bancos', 'icone': Icons.account_balance},
  };

  @override
  void initState() {
    super.initState();
    _carregarDados();
  }

  Future<void> _carregarDados() async {
    setState(() {
      _isLoading = true;
      _erro = null;
    });

    try {
      developer.log(
        'Carregando situação para ${widget.nomeCliente} - ${widget.nomeFazenda}',
        name: 'SituacaoFazendaPage',
      );

      final tiposSnapshot =
          await FirebaseFirestore.instance.collection('tiposTrabalho').get();

      Map<String, List<Map<String, dynamic>>> tiposPorSetor = {};

      for (var doc in tiposSnapshot.docs) {
        final dados = doc.data();
        final obrigatorioPorSetor =
            dados['obrigatorioPorSetor'] as Map<String, dynamic>? ?? {};

        for (var entry in obrigatorioPorSetor.entries) {
          if (entry.value == true) {
            final setorId = entry.key;
            tiposPorSetor.putIfAbsent(setorId, () => []);
            tiposPorSetor[setorId]!.add({
              'id': doc.id,
              'nome': dados['nome'] ?? '',
              'textoExplicativo': dados['textoExplicativo'] ?? '',
              'vantagensFazer': dados['vantagensFazer'] ?? '',
              'riscosNaoFazer': dados['riscosNaoFazer'] ?? '',
            });
          }
        }
      }

      final bool ehGestor = widget.acesso.ehGestor;
      // Gestor: filtra dono + fazenda na PRÓPRIA query (só igualdades — sem
      // índice novo). Sem alvo válido usa sentinela impossível: fail-closed.
      final String alvoQuery = widget.acesso.gestorValido
          ? widget.acesso.clienteUidAlvo!
          : '__sem_alvo__';
      final osSnapshot = ehGestor
          ? await FirebaseFirestore.instance
              .collection('ordensServico')
              .where('gestorId', isEqualTo: widget.acesso.gestorId)
              .where('clienteUid', isEqualTo: alvoQuery)
              .where('fazenda', isEqualTo: widget.nomeFazenda)
              .get()
          : await FirebaseFirestore.instance
              .collection('ordensServico')
              .where('clienteUid',
                  isEqualTo: FirebaseAuth.instance.currentUser?.uid)
              .where('fazenda', isEqualTo: widget.nomeFazenda)
              .get();

      final String? alvoUid = widget.acesso.clienteUidAlvo;

      Map<String, Map<String, dynamic>> osDoCliente = {};
      for (var doc in osSnapshot.docs) {
        final dados = doc.data();
        // Defesa em profundidade no modo gestor: reaplica os filtros da query.
        // FAIL-CLOSED: sem alvo válido, nenhuma O.S. entra.
        if (ehGestor) {
          if (!widget.acesso.gestorValido) continue;
          if ((dados['fazenda'] ?? '').toString() != widget.nomeFazenda) continue;
          if ((dados['clienteUid'] ?? '').toString() != alvoUid) continue;
        }
        final tipoServico = dados['tipoServico'] as String? ?? '';
        if (tipoServico.isNotEmpty) {
          osDoCliente[tipoServico] = {
            'id': doc.id,
            'status': dados['status'] ?? '',
            ...dados,
          };
        }
      }

      List<SetorStatus> setoresProcessados = [];

      for (var setorEntry in _setorConfig.entries) {
        final setorId = setorEntry.key;
        final setorNome = setorEntry.value['nome'] as String;
        final setorIcone = setorEntry.value['icone'] as IconData;

        final tiposDoSetor = tiposPorSetor[setorId] ?? [];

        if (tiposDoSetor.isEmpty) {
          setoresProcessados.add(SetorStatus(
            id: setorId,
            nome: setorNome,
            icone: setorIcone,
            statusGeral: 'concluido',
            percentual: 100,
            totalItens: 0,
            concluidos: 0,
            itens: [],
          ));
          continue;
        }

        List<Map<String, dynamic>> itensProcessados = [];
        int concluidos = 0;
        int emAndamento = 0;
        int pendentes = 0;

        for (var tipo in tiposDoSetor) {
          final tipoNome = tipo['nome'] as String;
          final os = osDoCliente[tipoNome];

          String status = 'faltando';
          if (os != null) {
            final osStatus = (os['status'] as String? ?? '').toLowerCase();
            if (osStatus == 'concluido' ||
                osStatus == 'finalizado' ||
                osStatus == 'concluída' ||
                osStatus == 'finalizada') {
              status = 'concluido';
              concluidos++;
            } else if (osStatus == 'em-andamento' ||
                osStatus == 'em andamento' ||
                osStatus == 'pausado') {
              status = 'em-andamento';
              emAndamento++;
            } else if (osStatus.isNotEmpty) {
              status = 'pendente';
              pendentes++;
            }
          }

          itensProcessados.add({
            'tipoId': tipo['id'],
            'nome': tipoNome,
            'textoExplicativo': tipo['textoExplicativo'],
            'vantagensFazer': tipo['vantagensFazer'],
            'riscosNaoFazer': tipo['riscosNaoFazer'],
            'status': status,
            'osId': os?['id'],
          });
        }

        final totalObrigatorios = tiposDoSetor.length;
        final percentual = totalObrigatorios > 0
            ? ((concluidos / totalObrigatorios) * 100).round()
            : 100;

        String statusGeral;
        if (concluidos == totalObrigatorios) {
          statusGeral = 'concluido';
        } else {
          int faltando =
              totalObrigatorios - concluidos - emAndamento - pendentes;
          if (faltando > 0) {
            statusGeral = 'faltando';
          } else {
            statusGeral = 'em-andamento';
          }
        }

        setoresProcessados.add(SetorStatus(
          id: setorId,
          nome: setorNome,
          icone: setorIcone,
          statusGeral: statusGeral,
          percentual: percentual,
          totalItens: totalObrigatorios,
          concluidos: concluidos,
          itens: itensProcessados,
        ));
      }

      setState(() {
        _setores = setoresProcessados;
        _isLoading = false;
      });
    } catch (e) {
      developer.log('Erro ao carregar dados: $e', name: 'SituacaoFazendaPage');
      setState(() {
        _erro = e.toString();
        _isLoading = false;
      });
    }
  }

  Color _getCorStatus(String status) {
    switch (status) {
      case 'concluido':
        return const Color(0xFF4CAF50);
      case 'em-andamento':
        return const Color(0xFFFF9800);
      case 'pendente':
        return const Color(0xFFFFC107);
      case 'faltando':
      default:
        return const Color(0xFFF44336);
    }
  }

  void _abrirSetor(SetorStatus setor) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => _SituacaoSetorPage(
          nomeCliente: widget.nomeCliente,
          nomeFazenda: widget.nomeFazenda,
          setor: setor,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const Color backgroundGradientStart = Color(0xFFFFFFFF);
    const Color backgroundGradientEnd = Color(0xFFE8F5E9);

    return Scaffold(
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

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(color: Color(0xFF388E3C)),
            SizedBox(height: 16),
            Text('Carregando situação...'),
          ],
        ),
      );
    }

    if (_erro != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, size: 48, color: Colors.red),
              const SizedBox(height: 16),
              const Text('Erro ao carregar dados',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(_erro!, textAlign: TextAlign.center),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                icon: const Icon(Icons.refresh),
                label: const Text('Tentar Novamente'),
                onPressed: _carregarDados,
              ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 20),
          
          // Botão voltar
          Align(
            alignment: Alignment.centerLeft,
            child: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new, color: Color(0xFF388E3C)),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
          
          // Título
          Text(
            'Situação da ${widget.nomeFazenda}',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              fontStyle: FontStyle.italic,
              color: Color(0xFF2E7D32),
            ),
          ),
          const SizedBox(height: 20),

          // Card informativo
          _buildMensagemTopo(),
          const SizedBox(height: 24),

          // Botões dos setores
          ..._setores.map((setor) => Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: _buildSetorButton(setor),
              )),
          
          const SizedBox(height: 40),
        ],
      ),
    );
  }

  /// Card informativo no topo
  Widget _buildMensagemTopo() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 0, vertical: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Ícone circular verde
          Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(
              color: Color(0xFF4CAF50),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.info_outline,
              color: Colors.white,
              size: 24,
            ),
          ),
          const SizedBox(width: 14),
          // Texto
          Expanded(
            child: Text(
              'Cada setor aqui representa um pilar da regularização. Quando todos estiverem verdes, seu imóvel estará totalmente regularizado.',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: Colors.grey[800],
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSetorButton(SetorStatus setor) {
    final corBotao = _getCorStatus(setor.statusGeral);

    return Material(
      color: corBotao,
      borderRadius: BorderRadius.circular(14),
      elevation: 2,
      shadowColor: corBotao.withOpacity(0.4),
      child: InkWell(
        onTap: () => _abrirSetor(setor),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 20),
          child: Row(
            children: [
              // Ícone do setor
              Icon(setor.icone, color: Colors.white, size: 28),
              const SizedBox(width: 16),
              // Nome do setor
              Expanded(
                child: Text(
                  setor.nome,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
              // Badge de percentual ou OK
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.25),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: setor.percentual == 100
                    ? const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.check, color: Colors.white, size: 18),
                          SizedBox(width: 4),
                          Text(
                            'OK',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      )
                    : Text(
                        '${setor.percentual} %',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// TELA 2: DETALHES DE UM SETOR (CARD + LISTA DE ITENS)
// ============================================================================

class _SituacaoSetorPage extends StatelessWidget {
  final String nomeCliente;
  final String nomeFazenda;
  final SetorStatus setor;

  const _SituacaoSetorPage({
    required this.nomeCliente,
    required this.nomeFazenda,
    required this.setor,
  });

  Color _getCorStatus(String status) {
    switch (status) {
      case 'concluido':
        return const Color(0xFF4CAF50);
      case 'em-andamento':
        return const Color(0xFFFF9800);
      case 'pendente':
        return const Color(0xFFFFC107);
      case 'faltando':
      default:
        return const Color(0xFFF44336);
    }
  }

  Color _getCorFundoStatus(String status) {
    switch (status) {
      case 'concluido':
        return const Color(0xFFE8F5E9);
      case 'em-andamento':
        return const Color(0xFFFFF3E0);
      case 'pendente':
        return const Color(0xFFFFFDE7);
      case 'faltando':
      default:
        return const Color(0xFFFFEBEE);
    }
  }

  IconData _getIconeStatus(String status) {
    switch (status) {
      case 'concluido':
        return Icons.check_circle;
      case 'em-andamento':
        return Icons.hourglass_top;
      case 'pendente':
        return Icons.schedule;
      case 'faltando':
      default:
        return Icons.cancel;
    }
  }

  String _getTextoStatus(String status) {
    switch (status) {
      case 'concluido':
        return 'Concluído';
      case 'em-andamento':
        return 'Em Andamento';
      case 'pendente':
        return 'Pendente';
      case 'faltando':
      default:
        return 'Não Iniciado';
    }
  }

  void _abrirDetalhe(BuildContext context, Map<String, dynamic> item) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => _DetalheRegularizacaoPage(
          tipoNome: item['nome'] ?? '',
          textoExplicativo: item['textoExplicativo'] ?? '',
          vantagensFazer: item['vantagensFazer'] ?? '',
          riscosNaoFazer: item['riscosNaoFazer'] ?? '',
          status: item['status'] ?? 'faltando',
          osId: item['osId'],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const Color agrogeoGreen = Color(0xFF388E3C);
    final corSetor = _getCorStatus(setor.statusGeral);
    final bool regularizado = setor.percentual == 100;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F5),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: Colors.black87),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Column(
          children: [
            const Text(
              'AGROGEO BRASIL',
              style: TextStyle(
                color: agrogeoGreen,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
            Text(
              setor.nome,
              style: const TextStyle(
                color: Colors.black54,
                fontSize: 12,
              ),
            ),
          ],
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            _buildResumoSetor(corSetor, regularizado),
            const SizedBox(height: 20),
            _buildListaItens(context),
          ],
        ),
      ),
    );
  }

  Widget _buildResumoSetor(Color corSetor, bool regularizado) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: regularizado
              ? [const Color(0xFF66BB6A), const Color(0xFF43A047)]
              : setor.statusGeral == 'em-andamento'
                  ? [const Color(0xFFFFB74D), const Color(0xFFFF9800)]
                  : [const Color(0xFFE57373), const Color(0xFFF44336)],
        ),
        boxShadow: [
          BoxShadow(
            color: corSetor.withOpacity(0.3),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 24),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.2),
              shape: BoxShape.circle,
            ),
            child: Icon(
              regularizado ? Icons.verified : Icons.warning_amber_rounded,
              size: 48,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            regularizado
                ? '${setor.nome} Regularizado'
                : '${setor.nome} Pendente',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            nomeFazenda,
            style: TextStyle(
              color: Colors.white.withOpacity(0.9),
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.25),
              borderRadius: BorderRadius.circular(30),
            ),
            child: Text(
              '${setor.percentual}% Concluído',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildListaItens(BuildContext context) {
    final corSetor = _getCorStatus(setor.statusGeral);
    final corFundoSetor = _getCorFundoStatus(setor.statusGeral);

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: corFundoSetor,
              borderRadius: setor.itens.isEmpty
                  ? BorderRadius.circular(16)
                  : const BorderRadius.only(
                      topLeft: Radius.circular(16),
                      topRight: Radius.circular(16),
                    ),
            ),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: corSetor.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(setor.icone, color: corSetor, size: 28),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        setor.nome,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: corSetor,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        setor.totalItens == 0
                            ? 'Nenhum item obrigatório'
                            : '${setor.concluidos}/${setor.totalItens} concluídos',
                        style: TextStyle(
                          color: Colors.grey[600],
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: corSetor,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: setor.percentual == 100
                      ? const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.check, color: Colors.white, size: 16),
                            SizedBox(width: 4),
                            Text(
                              'REGULARIZADO',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        )
                      : Text(
                          '${setor.percentual}%',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                ),
              ],
            ),
          ),
          if (setor.itens.isNotEmpty)
            ...setor.itens.asMap().entries.map((entry) {
              final index = entry.key;
              final item = entry.value;
              final isLast = index == setor.itens.length - 1;
              return _buildItemTile(context, item, isLast);
            })
          else
            Container(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Icon(Icons.check_circle_outline,
                      size: 48, color: Colors.green[300]),
                  const SizedBox(height: 12),
                  Text(
                    'Nenhum item obrigatório para este setor',
                    style: TextStyle(color: Colors.grey[600], fontSize: 16),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildItemTile(
      BuildContext context, Map<String, dynamic> item, bool isLast) {
    final status = item['status'] as String? ?? 'faltando';
    final corItem = _getCorStatus(status);

    return InkWell(
      onTap: () => _abrirDetalhe(context, item),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          border: isLast
              ? null
              : Border(
                  bottom: BorderSide(color: Colors.grey.shade200, width: 1),
                ),
          borderRadius: isLast
              ? const BorderRadius.only(
                  bottomLeft: Radius.circular(16),
                  bottomRight: Radius.circular(16),
                )
              : null,
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: corItem.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(_getIconeStatus(status), color: corItem, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item['nome'] ?? '',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _getTextoStatus(status),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: corItem,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: Colors.grey[400], size: 24),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// TELA 3: DETALHES DE UM ITEM ESPECÍFICO
// ============================================================================

class _DetalheRegularizacaoPage extends StatelessWidget {
  final String tipoNome;
  final String textoExplicativo;
  final String vantagensFazer;
  final String riscosNaoFazer;
  final String status;
  final String? osId;

  const _DetalheRegularizacaoPage({
    required this.tipoNome,
    required this.textoExplicativo,
    required this.vantagensFazer,
    required this.riscosNaoFazer,
    required this.status,
    this.osId,
  });

  Color _getCorStatus(String status) {
    switch (status) {
      case 'concluido':
        return const Color(0xFF4CAF50);
      case 'em-andamento':
        return const Color(0xFFFF9800);
      case 'pendente':
        return const Color(0xFFFFC107);
      case 'faltando':
      default:
        return const Color(0xFFF44336);
    }
  }

  IconData _getIconeStatus(String status) {
    switch (status) {
      case 'concluido':
        return Icons.check_circle;
      case 'em-andamento':
        return Icons.hourglass_top;
      case 'pendente':
        return Icons.schedule;
      case 'faltando':
      default:
        return Icons.cancel;
    }
  }

  String _getTextoStatus(String status) {
    switch (status) {
      case 'concluido':
        return 'Concluído';
      case 'em-andamento':
        return 'Em Andamento';
      case 'pendente':
        return 'Pendente';
      case 'faltando':
      default:
        return 'Não Iniciado';
    }
  }

  String _getDescricaoStatus(String status) {
    switch (status) {
      case 'concluido':
        return 'Este documento já foi concluído e está regularizado.';
      case 'em-andamento':
        return 'Este documento está sendo elaborado pela equipe.';
      case 'pendente':
        return 'Este documento está aguardando para ser iniciado.';
      case 'faltando':
      default:
        return 'Este documento ainda não foi iniciado. Entre em contato para regularizar.';
    }
  }

  @override
  Widget build(BuildContext context) {
    const Color agrogeoGreen = Color(0xFF388E3C);
    final corStatus = _getCorStatus(status);

    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F5),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: Colors.black87),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'Detalhes do Documento',
          style: TextStyle(
            color: Colors.black87,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.05),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tipoNome,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: corStatus.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: corStatus.withOpacity(0.3),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: corStatus.withOpacity(0.2),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            _getIconeStatus(status),
                            color: corStatus,
                            size: 28,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _getTextoStatus(status),
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: corStatus,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _getDescricaoStatus(status),
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.grey[600],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (textoExplicativo.isNotEmpty)
              _buildInfoCard(
                titulo: 'O que é?',
                conteudo: textoExplicativo,
                icone: Icons.info_outline,
                corIcone: Colors.blue,
              ),
            if (vantagensFazer.isNotEmpty)
              _buildInfoCard(
                titulo: 'Vantagens de Regularizar',
                conteudo: vantagensFazer,
                icone: Icons.thumb_up_alt_outlined,
                corIcone: Colors.green,
              ),
            if (riscosNaoFazer.isNotEmpty)
              _buildInfoCard(
                titulo: 'Riscos de Não Regularizar',
                conteudo: riscosNaoFazer,
                icone: Icons.warning_amber_outlined,
                corIcone: Colors.orange,
              ),
            const SizedBox(height: 16),
            _buildActionCard(context, agrogeoGreen),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoCard({
    required String titulo,
    required String conteudo,
    required IconData icone,
    required Color corIcone,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: corIcone.withOpacity(0.1),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(16),
                topRight: Radius.circular(16),
              ),
            ),
            child: Row(
              children: [
                Icon(icone, color: corIcone, size: 22),
                const SizedBox(width: 12),
                Text(
                  titulo,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: corIcone,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              conteudo,
              style: const TextStyle(
                fontSize: 15,
                height: 1.5,
                color: Colors.black87,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionCard(BuildContext context, Color agrogeoGreen) {
    if (status == 'concluido') {
      return Container(
        decoration: BoxDecoration(
          color: Colors.green.shade50,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.green.shade200),
        ),
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const Icon(Icons.verified, size: 48, color: Colors.green),
            const SizedBox(height: 12),
            const Text(
              'Documento Regularizado!',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.green,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Este documento já foi concluído com sucesso.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey[600], fontSize: 14),
            ),
          ],
        ),
      );
    }

    if (status == 'em-andamento' || status == 'pendente') {
      return Container(
        decoration: BoxDecoration(
          color: Colors.orange.shade50,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.orange.shade200),
        ),
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Icon(
              status == 'em-andamento' ? Icons.hourglass_top : Icons.schedule,
              size: 48,
              color: Colors.orange,
            ),
            const SizedBox(height: 12),
            Text(
              status == 'em-andamento'
                  ? 'Documento em Elaboração'
                  : 'Documento Aguardando Início',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.orange,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              status == 'em-andamento'
                  ? 'Estamos trabalhando neste documento. Acompanhe o progresso na área de Ordens de Serviço.'
                  : 'Este documento está aguardando para ser iniciado. Em breve começaremos a trabalhar nele.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey[600], fontSize: 14),
            ),
          ],
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          const Icon(Icons.assignment_late_outlined, size: 48, color: Colors.red),
          const SizedBox(height: 12),
          const Text(
            'Documento Pendente',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.red,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Entre em contato com a AGROGEO BRASIL para regularizar este documento.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey[600], fontSize: 14),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              icon: const Icon(Icons.chat, color: Colors.white),
              label: const Text(
                'Entrar em Contato',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: agrogeoGreen,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                elevation: 2,
              ),
              onPressed: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Entre em contato pelo WhatsApp ou pelo menu principal.',
                    ),
                    backgroundColor: Colors.green,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}