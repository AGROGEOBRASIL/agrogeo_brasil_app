// lib/services/acesso_usuario_service.dart
//
// Resolve o contexto de acesso do usuário logado (cliente x gestor) lendo o
// cadastro em `clientes` por authUid e, quando necessário, verificando se há
// O.S. vinculadas por gestorId. Persiste o resultado em SharedPreferences,
// mantendo as chaves já usadas pelas telas existentes.
//
// Considera GESTOR quando (nesta ordem, sem depender só da query de O.S.):
//   - clientes.isGestor == true, ou
//   - clientes.perfil == "gestor", ou
//   - existe ao menos uma O.S. com gestorId == clienteDocId (confirmação extra).
//
// IMPORTANTE: a query por gestorId só é liberada DEPOIS de publicar as regras
// novas. Enquanto não publicar, a detecção depende da flag isGestor/perfil no
// cadastro (gravada pelo painel web em gestores.js ao vincular O.S.).
import 'dart:developer' as developer;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DadosAcessoUsuario {
  final String clienteDocId;
  final String clienteNome;
  final String clienteUid;
  final bool isGestor;

  // VISITANTE: conta criada pelo próprio usuário no app (autocadastro), SEM
  // cadastro em `clientes`. Tem acesso só ao GeoPDF + solicitar análise +
  // contato. Vira cliente quando o painel preencher clientes.authUid.
  final bool isVisitante;

  const DadosAcessoUsuario({
    required this.clienteDocId,
    required this.clienteNome,
    required this.clienteUid,
    required this.isGestor,
    this.isVisitante = false,
  });

  String get modoAcesso =>
      isVisitante ? 'visitante' : (isGestor ? 'gestor' : 'cliente');
}

class AcessoUsuarioService {
  static final FirebaseFirestore _fs = FirebaseFirestore.instance;

  static void _log(String msg) =>
      developer.log(msg, name: 'AcessoUsuarioService');

  /// Lê o cadastro do cliente por authUid e decide se é gestor.
  static Future<DadosAcessoUsuario> resolverAcesso(String uid) async {
    _log('RESOLVE_ACESSO uid=$uid');

    String clienteDocId = '';
    String clienteNome = 'Cliente';
    String cpfCnpj = '';
    bool isGestorCampo = false;
    String perfil = '';
    bool temOSComoGestor = false;
    String motivo = '';

    try {
      final snap = await _fs
          .collection('clientes')
          .where('authUid', isEqualTo: uid)
          .limit(1)
          .get();
      if (snap.docs.isNotEmpty) {
        final doc = snap.docs.first;
        clienteDocId = doc.id;
        final data = doc.data();
        clienteNome = (data['nome'] as String?) ?? 'Cliente';
        cpfCnpj =
            (data['cpfCnpj'] ?? data['cpf'] ?? data['cnpj'] ?? '').toString();
        perfil = (data['perfil'] as String?)?.toLowerCase().trim() ?? '';
        isGestorCampo = data['isGestor'] == true;
      } else {
        motivo = 'nenhum cadastro em clientes com authUid==uid';
      }
    } catch (e) {
      // Sem uma leitura BEM-SUCEDIDA de `clientes` é impossível afirmar que o
      // usuário é visitante — engolir o erro aqui rebaixava cliente/gestor
      // para visitante ao reabrir offline (e o chamador ainda persistia
      // isso por cima do perfil salvo). Propaga: quem chama (painel_page)
      // cai no perfil já guardado em SharedPreferences.
      _log('RESOLVE_ACESSO erro ao ler clientes (propagando): $e');
      rethrow;
    }

    _log('clienteDocId=$clienteDocId');
    _log('nome=$clienteNome');
    _log('cpfCnpj=$cpfCnpj');
    _log('isGestorCampo=$isGestorCampo');
    _log('perfil=$perfil');

    // 1) Fonte primária: flag/perfil no cadastro (NÃO depende de regras novas).
    bool isGestor = isGestorCampo || perfil == 'gestor';

    // 2) Confirmação extra por O.S. vinculadas. Se as regras novas ainda não
    //    foram publicadas, esta query é NEGADA — por isso ela é só reforço.
    if (clienteDocId.isNotEmpty) {
      try {
        final os = await _fs
            .collection('ordensServico')
            .where('gestorId', isEqualTo: clienteDocId)
            .limit(1)
            .get();
        temOSComoGestor = os.docs.isNotEmpty;
        if (temOSComoGestor) isGestor = true;
      } catch (e) {
        _log('RESOLVE_ACESSO query gestorId falhou '
            '(provável regras não publicadas): $e');
        if (!isGestor) {
          motivo = 'flag ausente e query gestorId falhou '
              '(publique o firestore.rules): $e';
        }
      }
    }

    if (!isGestor && motivo.isEmpty) {
      motivo = 'sem flag isGestor/perfil e sem O.S. com gestorId==clienteDocId';
    }

    // VISITANTE: sem cadastro em `clientes`. Busca o nome no autocadastro do
    // app (usuariosApp/{uid}, gravado na tela de criar conta). Se a leitura
    // falhar (offline / regras antigas), segue como visitante sem nome — as
    // telas caem no rótulo padrão.
    final bool isVisitante = clienteDocId.isEmpty;
    if (isVisitante) {
      try {
        final u = await _fs.collection('usuariosApp').doc(uid).get();
        final nome = (u.data()?['nome'] as String?)?.trim();
        if (nome != null && nome.isNotEmpty) clienteNome = nome;
      } catch (e) {
        _log('RESOLVE_ACESSO leitura usuariosApp falhou: $e');
      }
    }

    _log('temOSComoGestor=$temOSComoGestor');
    _log('isVisitante=$isVisitante');
    _log('isGestorFinal=$isGestor '
        'modoAcesso=${isVisitante ? 'visitante' : (isGestor ? 'gestor' : 'cliente')} '
        'motivo=${isGestor ? 'OK' : motivo}');

    return DadosAcessoUsuario(
      clienteDocId: clienteDocId,
      clienteNome: clienteNome,
      clienteUid: uid,
      isGestor: isGestor,
      isVisitante: isVisitante,
    );
  }

  /// Limpa TODAS as chaves de sessão (evita herdar dados de usuário anterior).
  static Future<void> limparSessao(SharedPreferences prefs) async {
    await prefs.remove('clienteDocId');
    await prefs.remove('clienteNome');
    await prefs.remove('clienteUid');
    await prefs.remove('isGestor');
    await prefs.remove('isVisitante');
    await prefs.remove('modoAcesso');
    await prefs.remove('gestorId');
  }

  /// Persiste as chaves usadas pelas telas (mantém compatibilidade) + gestor.
  static Future<void> salvar(DadosAcessoUsuario dados) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('clienteDocId', dados.clienteDocId);
    await prefs.setString('clienteNome', dados.clienteNome);
    await prefs.setString('clienteUid', dados.clienteUid);
    await prefs.setBool('isGestor', dados.isGestor);
    await prefs.setBool('isVisitante', dados.isVisitante);
    await prefs.setString('modoAcesso', dados.modoAcesso);
    await prefs.setString('gestorId', dados.isGestor ? dados.clienteDocId : '');
  }
}
