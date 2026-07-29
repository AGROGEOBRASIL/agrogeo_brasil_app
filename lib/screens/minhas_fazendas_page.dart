// lib/screens/minhas_fazendas_page.dart
//
// 🔥 GESTOR HÍBRIDO (dono + gestor): lista as fazendas em que o usuário
// logado é o PROPRIETÁRIO, unificando DUAS fontes:
//   A) coleção `fazendas`      .where('clienteUid' == uid)  -> nomeFazenda
//   B) coleção `ordensServico` .where('clienteUid' == uid)  -> fazenda
// Pode existir O.S. própria sem cadastro em `fazendas` (ou cadastro sem
// clienteUid preenchido) — por isso a lista NÃO depende só de `fazendas`.
// Duplicadas são removidas pelo nome normalizado (minúsculo, sem acento);
// cada item mostra a origem ("Cadastro da fazenda" / "O.S. própria").
//
// Cada fazenda abre FazendaDepartamentosPage no fluxo NORMAL de cliente
// (AcessoContexto padrão) — aqui não há nada de gestor (NUNCA usar gestorId):
// O.S., situação da fazenda e acordos aparecem como para qualquer dono.

import 'dart:developer' as developer;

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'fazenda_departamentos_page.dart';

/// Fazenda do próprio usuário, unificada das duas fontes.
class _FazendaPropria {
  final String nome;
  bool temCadastro = false; // veio da coleção `fazendas`
  bool temOS = false; // veio de `ordensServico` (O.S. própria)

  _FazendaPropria(this.nome);

  String get origem {
    if (temCadastro && temOS) return 'Cadastro da fazenda · O.S. própria';
    if (temCadastro) return 'Cadastro da fazenda';
    return 'O.S. própria';
  }
}

class MinhasFazendasPage extends StatefulWidget {
  /// Nome completo do cliente logado (repassado ao FazendaDepartamentosPage,
  /// que o usa nas consultas por nome — mesmo contrato do painel).
  final String nomeCliente;

  const MinhasFazendasPage({super.key, required this.nomeCliente});

  @override
  State<MinhasFazendasPage> createState() => _MinhasFazendasPageState();
}

class _MinhasFazendasPageState extends State<MinhasFazendasPage> {
  static const Color agrogeoGreen = Color(0xFF388E3C);
  static const Color topGradientColor = Color(0xFFE8F5E9);
  static const Color cardBackground = Colors.white;
  static const Color textColor = Colors.black87;

  late Future<List<_FazendaPropria>> _futuroFazendas;

  @override
  void initState() {
    super.initState();
    _futuroFazendas = _carregarFazendasProprias();
  }

  void _recarregar() {
    setState(() {
      _futuroFazendas = _carregarFazendasProprias();
    });
  }

  /// Normaliza o nome para dedup: minúsculo, sem espaços nas pontas, sem acento.
  String _normalizar(String txt) {
    const comAcento = 'áàâãäéèêëíìîïóòôõöúùûüç';
    const semAcento = 'aaaaaeeeeiiiiooooouuuuc';
    var r = txt.trim().toLowerCase();
    for (var i = 0; i < comAcento.length; i++) {
      r = r.replaceAll(comAcento[i], semAcento[i]);
    }
    return r;
  }

  /// Consulta as DUAS fontes e monta a lista unificada, sem duplicadas.
  /// As fazendas do cadastro são processadas primeiro para o nome "oficial"
  /// (nomeFazenda) vencer quando a O.S. tiver o mesmo nome com outra grafia.
  Future<List<_FazendaPropria>> _carregarFazendasProprias() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final Map<String, _FazendaPropria> unificadas = {};
    int fazendasCollectionCount = 0;
    int ordensPropriasCount = 0;

    if (uid != null) {
      // A) Cadastros de fazenda do dono.
      try {
        final snap = await FirebaseFirestore.instance
            .collection('fazendas')
            .where('clienteUid', isEqualTo: uid)
            .get();
        fazendasCollectionCount = snap.docs.length;
        for (final doc in snap.docs) {
          final nome =
              ((doc.data()['nomeFazenda']) ?? '').toString().trim();
          if (nome.isEmpty) continue;
          unificadas
              .putIfAbsent(_normalizar(nome), () => _FazendaPropria(nome))
              .temCadastro = true;
        }
      } catch (e) {
        developer.log('MINHAS_FAZENDAS_DEBUG erro na consulta fazendas: $e',
            name: 'MinhasFazendasPage');
      }

      // B) O.S. em que o usuário é o dono (clienteUid).
      try {
        final snap = await FirebaseFirestore.instance
            .collection('ordensServico')
            .where('clienteUid', isEqualTo: uid)
            .get();
        ordensPropriasCount = snap.docs.length;
        for (final doc in snap.docs) {
          final nome = ((doc.data()['fazenda']) ?? '').toString().trim();
          if (nome.isEmpty) continue;
          unificadas
              .putIfAbsent(_normalizar(nome), () => _FazendaPropria(nome))
              .temOS = true;
        }
      } catch (e) {
        developer.log(
            'MINHAS_FAZENDAS_DEBUG erro na consulta ordensServico: $e',
            name: 'MinhasFazendasPage');
      }
    }

    final lista = unificadas.values.toList()
      ..sort((a, b) =>
          _normalizar(a.nome).compareTo(_normalizar(b.nome)));

    developer.log(
        'MINHAS_FAZENDAS_DEBUG uid=$uid '
        'fazendasCollectionCount=$fazendasCollectionCount '
        'ordensPropriasCount=$ordensPropriasCount '
        'fazendasUnificadasCount=${lista.length}',
        name: 'MinhasFazendasPage');

    return lista;
  }

  void _abrirFazenda(BuildContext context, String nomeFazenda) {
    if (widget.nomeCliente.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Erro: dados do cliente não disponíveis.')),
      );
      return;
    }
    // Fluxo NORMAL de cliente/dono (acesso padrão) — sem gestorId.
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => FazendaDepartamentosPage(
          nomeFazenda: nomeFazenda,
          nomeCliente: widget.nomeCliente,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: topGradientColor,
      appBar: AppBar(
        backgroundColor: agrogeoGreen,
        foregroundColor: Colors.white,
        title: const Text('Minhas fazendas'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Atualizar',
            onPressed: _recarregar,
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            margin: const EdgeInsets.fromLTRB(20, 16, 20, 4),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: agrogeoGreen.withOpacity(0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: agrogeoGreen.withOpacity(0.25)),
            ),
            child: Row(
              children: [
                const Icon(Icons.home_work, color: agrogeoGreen),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Fazendas no seu nome, como proprietário — do cadastro e '
                    'das suas O.S. As fazendas que você administra para outros '
                    'donos ficam em "Fazendas vinculadas".',
                    style: TextStyle(fontSize: 13, color: Colors.grey[800]),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<_FazendaPropria>>(
              future: _futuroFazendas,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                      child: CircularProgressIndicator(color: agrogeoGreen));
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Erro ao carregar fazendas: ${snapshot.error}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                final fazendas = snapshot.data ?? const <_FazendaPropria>[];
                if (fazendas.isEmpty) {
                  return const Center(
                    child: Text('Nenhuma fazenda no seu nome.',
                        style: TextStyle(color: Colors.grey)),
                  );
                }

                return RefreshIndicator(
                  color: agrogeoGreen,
                  onRefresh: () async => _recarregar(),
                  child: ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                    itemCount: fazendas.length,
                    itemBuilder: (context, index) {
                      final fazenda = fazendas[index];
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8.0),
                        child: Material(
                          color: cardBackground,
                          borderRadius: BorderRadius.circular(20),
                          elevation: 4.0,
                          shadowColor: Colors.black.withOpacity(0.2),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: () => _abrirFazenda(context, fazenda.nome),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  vertical: 14.0, horizontal: 16.0),
                              child: Row(
                                children: [
                                  const Icon(Icons.agriculture,
                                      color: agrogeoGreen),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          fazenda.nome,
                                          style: const TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w600,
                                            color: textColor,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          fazenda.origem,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: Colors.grey[600],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(Icons.chevron_right,
                                      color: Colors.grey[400]),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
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
