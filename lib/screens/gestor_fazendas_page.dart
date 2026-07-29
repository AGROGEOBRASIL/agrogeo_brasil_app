// lib/screens/gestor_fazendas_page.dart
//
// GESTOR — "Fazendas vinculadas".
// Monta a lista de fazendas a partir de ordensServico.where('gestorId', == gestorId),
// agrupando por (clienteUid | fazenda). O.S. legada SEM clienteUid vira card
// informativo NÃO navegável (fail-closed — sem fallback por nome, que fundia
// donos homônimos e vazava O.S. de outros clientes; P0 da auditoria).
// NÃO depende da coleção `fazendas` (o vínculo seguro está nas O.S.).
//
// Ao tocar numa fazenda vinculada, abre FazendaDepartamentosPage em modo gestor.
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';

import '../models/acesso_contexto.dart';
import '../services/financeiro_app_core.dart';
import 'fazenda_departamentos_page.dart';

class GestorFazendasPage extends StatelessWidget {
  final String gestorId;
  final String nomeGestor;

  const GestorFazendasPage({
    super.key,
    required this.gestorId,
    required this.nomeGestor,
  });

  static const Color agrogeoGreen = Color(0xFF388E3C);
  static const Color brasilYellow = Color(0xFFFFD600);

  static String _texto(dynamic v) => (v ?? '').toString().trim();

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: agrogeoGreen),
        title: const Text(
          'Fazendas vinculadas',
          style: TextStyle(
            color: agrogeoGreen,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
        centerTitle: true,
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFFFFFF), Color(0xFFE8F5E9)],
            stops: [0.0, 0.7],
          ),
        ),
        child: SafeArea(
          top: false,
          child: StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collection('ordensServico')
                .where('gestorId', isEqualTo: gestorId)
                .snapshots(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('Erro ao carregar fazendas: ${snapshot.error}',
                        textAlign: TextAlign.center),
                  ),
                );
              }
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(
                    child: CircularProgressIndicator(color: agrogeoGreen));
              }

              final docs = snapshot.data?.docs ?? [];
              if (docs.isEmpty) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Nenhuma fazenda vinculada a você ainda.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 16, color: Colors.grey),
                    ),
                  ),
                );
              }

              final grupos = _agrupar(docs);

              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                itemCount: grupos.length,
                itemBuilder: (context, index) {
                  final g = grupos[index];
                  return _buildCard(context, g, currency);
                },
              );
            },
          ),
        ),
      ),
    );
  }

  List<_GrupoFazenda> _agrupar(List<QueryDocumentSnapshot> docs) {
    final Map<String, _GrupoFazenda> mapa = {};

    for (final doc in docs) {
      final data = doc.data() as Map<String, dynamic>;
      final fazenda = _texto(data['fazenda']);
      final clienteUid = _texto(data['clienteUid']);
      final nomeCliente = _texto(data['nomeCliente']);

      // Filha de pacote não tem cobrança própria e cancelada sai da carteira
      // (mesma régua do painel e da tela de Acordos).
      if (FinanceiroAppCore.isFilhaPacote(data) ||
          FinanceiroAppCore.isCancelada(data)) {
        continue;
      }

      // Chave: clienteUid|fazenda. O.S. sem clienteUid vai para um grupo
      // próprio NÃO navegável — sem fallback por nome (vazava homônimos).
      final chave = clienteUid.isNotEmpty
          ? '$clienteUid|$fazenda'
          : 'sem-uid|$nomeCliente|$fazenda';

      final g = mapa.putIfAbsent(
        chave,
        () => _GrupoFazenda(
          fazenda: fazenda.isEmpty ? 'Fazenda não informada' : fazenda,
          proprietario: nomeCliente.isEmpty ? 'Proprietário não informado' : nomeCliente,
          clienteUid: clienteUid.isEmpty ? null : clienteUid,
        ),
      );

      // Totais pelo motor canônico: pago = histórico de pagamentos;
      // pendente = valorReceber com piso de pendência do painel.
      final valorTotal = FinanceiroAppCore.toDouble(data['valorTotal']);
      final totalPago = FinanceiroAppCore.calcularReceitaOS(data);
      final saldo = FinanceiroAppCore.valorReceberGravado(data);

      g.qtd += 1;
      g.contratado += valorTotal;
      g.pago += totalPago;
      if (saldo > FinanceiroAppCore.limiarVencidoMinimo) g.pendente += saldo;
    }

    final lista = mapa.values.toList();
    lista.sort((a, b) {
      final cmp = a.proprietario.toLowerCase().compareTo(b.proprietario.toLowerCase());
      if (cmp != 0) return cmp;
      return a.fazenda.toLowerCase().compareTo(b.fazenda.toLowerCase());
    });
    return lista;
  }

  Widget _buildCard(
      BuildContext context, _GrupoFazenda g, NumberFormat currency) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          final alvo = g.clienteUid;
          if (alvo == null || alvo.isEmpty) {
            // Fail-closed: sem vínculo de dono não há navegação (o backfill de
            // clienteUid nas O.S. legadas é feito pelo painel).
            showDialog<void>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Fazenda aguardando vinculação'),
                content: Text(
                  'As ordens de serviço da fazenda "${g.fazenda}" ainda não '
                  'foram vinculadas ao cadastro do proprietário. '
                  'Entre em contato com a AGROGEO BRASIL para liberar o acesso.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Entendi'),
                  ),
                ],
              ),
            );
            return;
          }
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => FazendaDepartamentosPage(
                nomeCliente: g.proprietario,
                nomeFazenda: g.fazenda,
                acesso: AcessoContexto.gestorCliente(
                  gestorId: gestorId,
                  clienteUidAlvo: alvo,
                ),
              ),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: agrogeoGreen.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.agriculture, color: agrogeoGreen),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          g.fazenda,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF2E7D32),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Proprietário: ${g.proprietario}',
                          style: TextStyle(fontSize: 13, color: Colors.grey[700]),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: agrogeoGreen,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${g.qtd} O.S.',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const Divider(height: 20),
              _linhaValor('Total contratado', g.contratado, currency, Colors.grey[800]!),
              const SizedBox(height: 6),
              _linhaValor('Total pago', g.pago, currency, const Color(0xFF4CAF50)),
              const SizedBox(height: 6),
              _linhaValor('Total pendente', g.pendente, currency,
                  g.pendente > 0 ? const Color(0xFFF44336) : Colors.grey),
              if (g.clienteUid == null) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(Icons.lock_outline, size: 16, color: Colors.grey[600]),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Aguardando vinculação do proprietário',
                        style:
                            TextStyle(fontSize: 12, color: Colors.grey[600]),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _linhaValor(
      String titulo, double valor, NumberFormat currency, Color cor) {
    return Row(
      children: [
        Expanded(
          child: Text(titulo,
              style: TextStyle(fontSize: 13, color: Colors.grey[600])),
        ),
        Text(
          currency.format(valor),
          style: TextStyle(
              fontSize: 14, fontWeight: FontWeight.bold, color: cor),
        ),
      ],
    );
  }
}

class _GrupoFazenda {
  final String fazenda;
  final String proprietario;
  final String? clienteUid;
  int qtd = 0;
  double contratado = 0;
  double pago = 0;
  double pendente = 0;

  _GrupoFazenda({
    required this.fazenda,
    required this.proprietario,
    required this.clienteUid,
  });
}
