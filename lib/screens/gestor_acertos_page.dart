// lib/screens/gestor_acertos_page.dart
//
// GESTOR — "Acertos do gestor" (somente leitura).
// Calcula em TEMPO REAL a partir de ordensServico.where('gestorId', == gestorId).
// NÃO cria coleção paralela e NÃO altera o modelo financeiro. Mostra os totais
// gerais e agrupa por fazenda/proprietário; ao expandir, lista as O.S. do grupo.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';

class GestorAcertosPage extends StatelessWidget {
  final String gestorId;
  final String nomeGestor;

  const GestorAcertosPage({
    super.key,
    required this.gestorId,
    required this.nomeGestor,
  });

  static const Color agrogeoGreen = Color(0xFF388E3C);
  static const Color corPago = Color(0xFF4CAF50);
  static const Color corPendente = Color(0xFFF44336);
  static const Color corVencido = Color(0xFFC62828);

  static double _toDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString().replaceAll(',', '.')) ?? 0.0;
  }

  static String _texto(dynamic v) => (v ?? '').toString().trim();

  static DateTime? _parseData(dynamic value) {
    if (value == null) return null;
    if (value is Timestamp) return value.toDate();
    if (value is String && value.length >= 10) {
      try {
        final p = value.substring(0, 10).split('-');
        if (p.length == 3) {
          return DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]), 12);
        }
      } catch (_) {}
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F5),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: agrogeoGreen),
        title: const Text(
          'Acertos do gestor',
          style: TextStyle(
              color: agrogeoGreen, fontWeight: FontWeight.bold, fontSize: 18),
        ),
        centerTitle: true,
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('ordensServico')
            .where('gestorId', isEqualTo: gestorId)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Erro ao carregar acertos: ${snapshot.error}',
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
                child: Text('Nenhuma O.S. vinculada a você ainda.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, color: Colors.grey)),
              ),
            );
          }

          final grupos = _agrupar(docs);

          double totalContratado = 0, totalPago = 0, totalPendente = 0, totalVencido = 0;
          int totalOS = 0;
          for (final g in grupos) {
            totalContratado += g.contratado;
            totalPago += g.pago;
            totalPendente += g.pendente;
            totalVencido += g.vencido;
            totalOS += g.ordens.length;
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              _buildResumoGeral(
                currency,
                contratado: totalContratado,
                pago: totalPago,
                pendente: totalPendente,
                vencido: totalVencido,
                qtdFazendas: grupos.length,
                qtdOS: totalOS,
              ),
              const SizedBox(height: 16),
              const Text('Por fazenda / proprietário',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: agrogeoGreen)),
              const SizedBox(height: 8),
              ...grupos.map((g) => _buildGrupoTile(g, currency)),
            ],
          );
        },
      ),
    );
  }

  List<_GrupoAcerto> _agrupar(List<QueryDocumentSnapshot> docs) {
    final Map<String, _GrupoAcerto> mapa = {};
    final hoje = DateTime.now();

    for (final doc in docs) {
      final data = doc.data() as Map<String, dynamic>;
      final fazenda = _texto(data['fazenda']);
      final clienteUid = _texto(data['clienteUid']);
      final nomeCliente = _texto(data['nomeCliente']);

      final chaveDono = clienteUid.isNotEmpty ? clienteUid : nomeCliente;
      final chave = '$chaveDono|$fazenda';

      final g = mapa.putIfAbsent(
        chave,
        () => _GrupoAcerto(
          fazenda: fazenda.isEmpty ? 'Fazenda não informada' : fazenda,
          proprietario:
              nomeCliente.isEmpty ? 'Proprietário não informado' : nomeCliente,
        ),
      );

      final valorTotal = _toDouble(data['valorTotal']);
      final valorEntrada = _toDouble(data['valorEntrada']);
      final valorRecebido = _toDouble(data['valorRecebido']);
      final pago = valorEntrada + valorRecebido;
      final pendente = math.max(valorTotal - pago, 0.0);

      // "Vencido" com segurança: só conta quando há saldo e a dataPrevista
      // já passou. Sem dataPrevista, não presume inadimplência.
      double vencido = 0;
      final dataPrevista = _parseData(data['dataPrevista']);
      if (pendente > 0 && dataPrevista != null) {
        if (dataPrevista.isBefore(DateTime(hoje.year, hoje.month, hoje.day))) {
          vencido = pendente;
        }
      }

      g.contratado += valorTotal;
      g.pago += pago;
      g.pendente += pendente;
      g.vencido += vencido;
      g.ordens.add(_OrdemResumo(
        tipoServico: _tituloServico(data),
        proprietario: nomeCliente,
        fazenda: fazenda,
        valorTotal: valorTotal,
        valorEntrada: valorEntrada,
        valorRecebido: valorRecebido,
        pago: pago,
        pendente: pendente,
        vencido: vencido,
        statusPagamento: _texto(data['statusPagamento']),
        pagoAVista: data['pagoAVista'] == true,
        historico: (data['historicoPagamentos'] as List<dynamic>?) ?? const [],
      ));
    }

    final lista = mapa.values.toList();
    lista.sort((a, b) {
      if (b.vencido != a.vencido) return b.vencido.compareTo(a.vencido);
      final cmp = a.proprietario.toLowerCase().compareTo(b.proprietario.toLowerCase());
      if (cmp != 0) return cmp;
      return a.fazenda.toLowerCase().compareTo(b.fazenda.toLowerCase());
    });
    return lista;
  }

  static String _tituloServico(Map<String, dynamic> data) {
    final tipo = _texto(data['tipoServico']);
    if (tipo.isNotEmpty && tipo.toLowerCase() != 'outro') return tipo;
    final outro = _texto(data['outroServico']);
    if (outro.isNotEmpty) return outro;
    final desc = _texto(data['descricao']);
    if (desc.isNotEmpty) return desc;
    return 'Ordem de serviço';
  }

  Widget _buildResumoGeral(
    NumberFormat currency, {
    required double contratado,
    required double pago,
    required double pendente,
    required double vencido,
    required int qtdFazendas,
    required int qtdOS,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
            decoration: BoxDecoration(
              color: agrogeoGreen.withOpacity(0.1),
              borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(16), topRight: Radius.circular(16)),
            ),
            child: Row(
              children: [
                const Icon(Icons.summarize, color: agrogeoGreen),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Resumo — $nomeGestor',
                    style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: agrogeoGreen),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _linha('Total contratado', currency.format(contratado),
                    Colors.grey[800]!),
                const Divider(height: 18),
                _linha('Total já pago', currency.format(pago), corPago),
                const Divider(height: 18),
                _linha('Total pendente', currency.format(pendente),
                    pendente > 0 ? corPendente : Colors.grey,
                    destaque: pendente > 0),
                if (vencido > 0) ...[
                  const Divider(height: 18),
                  _linha('Total vencido', currency.format(vencido), corVencido,
                      destaque: true),
                ],
                const Divider(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: _mini('Fazendas', '$qtdFazendas'),
                    ),
                    Expanded(
                      child: _mini('Ordens de serviço', '$qtdOS'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _mini(String label, String valor) {
    return Column(
      children: [
        Text(valor,
            style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: agrogeoGreen)),
        Text(label, style: TextStyle(fontSize: 12, color: Colors.grey[600])),
      ],
    );
  }

  Widget _linha(String titulo, String valor, Color cor, {bool destaque = false}) {
    return Row(
      children: [
        Expanded(
          child: Text(titulo,
              style: TextStyle(
                  fontSize: 14,
                  color: Colors.grey[700],
                  fontWeight: FontWeight.w500)),
        ),
        Text(valor,
            style: TextStyle(
                fontSize: destaque ? 17 : 15,
                fontWeight: FontWeight.bold,
                color: cor)),
      ],
    );
  }

  Widget _buildGrupoTile(_GrupoAcerto g, NumberFormat currency) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Theme(
        data: ThemeData(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          title: Text(g.fazenda,
              style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: Color(0xFF2E7D32))),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${g.proprietario} · ${g.ordens.length} O.S.\n'
              'Pago ${currency.format(g.pago)} · Pendente ${currency.format(g.pendente)}'
              '${g.vencido > 0 ? ' · Vencido ${currency.format(g.vencido)}' : ''}',
              style: TextStyle(fontSize: 12, color: Colors.grey[700], height: 1.4),
            ),
          ),
          children: g.ordens.map((o) => _buildOrdem(o, currency)).toList(),
        ),
      ),
    );
  }

  Widget _buildOrdem(_OrdemResumo o, NumberFormat currency) {
    final bool quitado = o.pendente <= 0.01;
    final Color cor = quitado
        ? corPago
        : (o.vencido > 0 ? corVencido : corPendente);
    final String statusTxt = quitado
        ? 'Quitado'
        : (o.vencido > 0 ? 'Vencido' : 'Em aberto');

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.grey[50],
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey[200]!),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(o.tipoServico,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 14)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                    color: cor, borderRadius: BorderRadius.circular(12)),
                child: Text(statusTxt,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          if (o.proprietario.isNotEmpty || o.fazenda.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Proprietário: ${o.proprietario.isEmpty ? '—' : o.proprietario} · Fazenda: ${o.fazenda.isEmpty ? '—' : o.fazenda}',
              style: TextStyle(fontSize: 12, color: Colors.grey[600]),
            ),
          ],
          const SizedBox(height: 8),
          _kv('Valor total', currency.format(o.valorTotal)),
          _kv('Valor entrada', currency.format(o.valorEntrada)),
          _kv('Valor recebido', currency.format(o.valorRecebido)),
          _kv('Valor pago', currency.format(o.pago)),
          _kv('Valor pendente', currency.format(o.pendente),
              cor: o.pendente > 0 ? corPendente : null),
          if (o.vencido > 0)
            _kv('Valor vencido', currency.format(o.vencido), cor: corVencido),
          if (o.statusPagamento.isNotEmpty)
            _kv('Status de pagamento', o.statusPagamento),
          if (o.historico.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Histórico de pagamentos',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey[700])),
            const SizedBox(height: 4),
            ...o.historico.map((item) {
              final m = (item as Map<String, dynamic>?) ?? {};
              final valor = _toDouble(m['valor']);
              final tipo = _texto(m['tipo']);
              final data = _parseData(m['data']) ?? _parseData(m['dataPagamento']);
              final dataTxt =
                  data != null ? DateFormat('dd/MM/yyyy').format(data) : '';
              return Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '• ${currency.format(valor)}'
                  '${tipo.isNotEmpty ? ' ($tipo)' : ''}'
                  '${dataTxt.isNotEmpty ? ' — $dataTxt' : ''}',
                  style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _kv(String k, String v, {Color? cor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        children: [
          Expanded(
            child: Text(k, style: TextStyle(fontSize: 12, color: Colors.grey[600])),
          ),
          Text(v,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: cor ?? Colors.grey[850])),
        ],
      ),
    );
  }
}

class _GrupoAcerto {
  final String fazenda;
  final String proprietario;
  double contratado = 0;
  double pago = 0;
  double pendente = 0;
  double vencido = 0;
  final List<_OrdemResumo> ordens = [];

  _GrupoAcerto({required this.fazenda, required this.proprietario});
}

class _OrdemResumo {
  final String tipoServico;
  final String proprietario;
  final String fazenda;
  final double valorTotal;
  final double valorEntrada;
  final double valorRecebido;
  final double pago;
  final double pendente;
  final double vencido;
  final String statusPagamento;
  final bool pagoAVista;
  final List<dynamic> historico;

  _OrdemResumo({
    required this.tipoServico,
    required this.proprietario,
    required this.fazenda,
    required this.valorTotal,
    required this.valorEntrada,
    required this.valorRecebido,
    required this.pago,
    required this.pendente,
    required this.vencido,
    required this.statusPagamento,
    required this.pagoAVista,
    required this.historico,
  });
}
