// lib/screens/cadastro_page.dart
//
// CRIAR CONTA — fluxo ÚNICO para todo mundo (substitui a dupla
// "Primeiro acesso" x "Criar conta", que confundia o usuário):
//
//   1) Tenta a Cloud Function `criarAcessoCliente` (a mesma do antigo
//      "Primeiro acesso"): se o CPF JÁ É CLIENTE cadastrado pela AGROGEO,
//      ela cria o login vinculado ao cadastro e a pessoa entra como CLIENTE
//      (vê fazendas/O.S.).
//   2) Se a função responder `not-found` (CPF não é cliente), cria a conta
//      direto no Auth ({cpf}@agrogeo.app) e a pessoa entra como VISITANTE
//      (Mapas de Campo + solicitar análise + contato). Sem aprovação, na hora.
//
// Nos dois caminhos o e-mail de login é determinístico ({cpf}@agrogeo.app) e
// o e-mail REAL informado fica para contato/recuperação de senha
// (clientes.emailContato no caminho 1; usuariosApp.email no caminho 2).
// Se o visitante virar cliente depois, o painel casa o CPF e preenche
// clientes.authUid — a mesma conta passa a ver tudo.

import 'dart:developer' as developer;
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mask_text_input_formatter/mask_text_input_formatter.dart';

import 'painel_page.dart';
import '../services/acesso_usuario_service.dart';

class CadastroPage extends StatefulWidget {
  const CadastroPage({super.key});

  @override
  State<CadastroPage> createState() => _CadastroPageState();
}

class _CadastroPageState extends State<CadastroPage> {
  static const Color primaryColor = Color(0xFF4CAF50);
  static const Color backgroundColor = Color(0xFFE8F5E9);

  final _formKey = GlobalKey<FormState>();
  final _nomeController = TextEditingController();
  final _cpfController = TextEditingController();
  final _telefoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _senhaController = TextEditingController();
  final _confirmaController = TextEditingController();
  bool _isLoading = false;

  final FirebaseAuth _auth = FirebaseAuth.instance;

  // Mesma região das demais callables do projeto (ver primeiro_acesso_page).
  final FirebaseFunctions _functions =
      FirebaseFunctions.instanceFor(region: 'southamerica-east1');

  final _cpfMask = MaskTextInputFormatter(
    mask: '###.###.###-##',
    filter: {"#": RegExp(r'[0-9]')},
  );
  final _foneMask = MaskTextInputFormatter(
    mask: '(##) #####-####',
    filter: {"#": RegExp(r'[0-9]')},
  );

  @override
  void dispose() {
    _nomeController.dispose();
    _cpfController.dispose();
    _telefoneController.dispose();
    _emailController.dispose();
    _senhaController.dispose();
    _confirmaController.dispose();
    super.dispose();
  }

  /// Validação completa de CPF (dígitos verificadores).
  static bool _cpfValido(String cpf) {
    if (cpf.length != 11) return false;
    if (RegExp(r'^(\d)\1{10}$').hasMatch(cpf)) return false; // 111.111...
    int dv(int n) {
      var soma = 0;
      for (var i = 0; i < n; i++) {
        soma += int.parse(cpf[i]) * (n + 1 - i);
      }
      final resto = (soma * 10) % 11;
      return resto == 10 ? 0 : resto;
    }

    return dv(9) == int.parse(cpf[9]) && dv(10) == int.parse(cpf[10]);
  }

  Future<void> _criarConta() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _isLoading = true);

    final nome = _nomeController.text.trim();
    final cpf = _cpfMask.getUnmaskedText(); // só dígitos
    final telefone = _telefoneController.text.trim();
    final email = _emailController.text.trim();
    final senha = _senhaController.text;

    try {
      // ---- Caminho 1: CPF de CLIENTE? A função valida e cria o login
      //      vinculado ao cadastro (mesma lógica do antigo "Primeiro acesso").
      try {
        final callable = _functions.httpsCallable('criarAcessoCliente');
        await callable.call<Map<String, dynamic>>({
          'cpf': cpf,
          'emailContato': email,
          'senha': senha,
        });
        developer.log('CADASTRO cliente reconhecido cpf=***',
            name: 'CadastroPage');
        await _entrarNoPainel(cpf, senha);
        return;
      } on FirebaseFunctionsException catch (e) {
        if (e.code == 'not-found') {
          // Não é cliente -> segue para o autocadastro (visitante) abaixo.
        } else if (e.code == 'already-exists') {
          _erro('Este CPF já possui acesso. Volte e entre pelo login — ou '
              'use "Esqueci minha senha".');
          return;
        } else if (e.code == 'invalid-argument') {
          _erro(e.message ??
              'Dados inválidos. Confira o CPF, o e-mail e a senha.');
          return;
        } else {
          // Rede/função indisponível: NÃO cria visitante às cegas (o CPF
          // poderia ser de cliente) — pede para tentar de novo.
          rethrow;
        }
      }

      // ---- Caminho 2: VISITANTE — conta direta no Auth, na hora.
      final cred = await _auth.createUserWithEmailAndPassword(
        email: '$cpf@agrogeo.app',
        password: senha,
      );
      final uid = cred.user!.uid;

      // Perfil mínimo do autocadastro (não fatal: sem as regras publicadas a
      // conta existe e o app segue como visitante sem perfil).
      try {
        await FirebaseFirestore.instance
            .collection('usuariosApp')
            .doc(uid)
            .set({
          'nome': nome,
          'cpf': cpf,
          'telefone': telefone,
          'email': email,
          'criadoEm': FieldValue.serverTimestamp(),
          'plataforma': Platform.isIOS ? 'ios' : 'android',
        });
      } catch (e) {
        developer.log('Falha ao gravar usuariosApp: $e', name: 'CadastroPage');
      }

      await _resolverESeguir(uid);
    } on FirebaseAuthException catch (e) {
      final msg = switch (e.code) {
        'email-already-in-use' =>
          'Este CPF já tem conta. Volte e entre pelo login — ou use '
              '"Esqueci minha senha".',
        'weak-password' => 'Senha muito fraca. Use ao menos 6 caracteres.',
        'network-request-failed' =>
          'Sem conexão. Criar a conta exige internet (só desta vez).',
        _ => 'Não foi possível criar a conta. Tente novamente.',
      };
      _erro(msg);
    } catch (e) {
      developer.log('Erro inesperado no cadastro: $e', name: 'CadastroPage');
      _erro('Não foi possível criar a conta agora. Verifique a internet e '
          'tente novamente.');
    } finally {
      if (mounted && _isLoading) setState(() => _isLoading = false);
    }
  }

  /// Caminho de CLIENTE: a função já criou a conta; loga e entra no painel.
  Future<void> _entrarNoPainel(String cpf, String senha) async {
    try {
      await _auth.signInWithEmailAndPassword(
        email: '$cpf@agrogeo.app',
        password: senha,
      );
    } on FirebaseAuthException {
      _erro('Seu acesso foi criado, mas não foi possível entrar '
          'automaticamente. Volte e entre pelo login com CPF e senha.');
      return;
    }
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;
    await _resolverESeguir(uid);
  }

  /// Resolve o contexto (cliente x visitante), persiste e abre o painel.
  Future<void> _resolverESeguir(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    await AcessoUsuarioService.limparSessao(prefs);
    final dados = await AcessoUsuarioService.resolverAcesso(uid);
    await AcessoUsuarioService.salvar(dados);

    developer.log('CADASTRO_OK uid=$uid modoAcesso=${dados.modoAcesso}',
        name: 'CadastroPage');

    if (mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (context) => const PainelPage()),
        (route) => false,
      );
    }
  }

  void _erro(String msg) {
    if (!mounted) return;
    setState(() => _isLoading = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: Colors.red,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: primaryColor),
        title: const Text(
          'Criar conta',
          style: TextStyle(color: primaryColor, fontWeight: FontWeight.bold),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(32, 8, 32, 32),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: primaryColor.withValues(alpha: 0.3)),
                    ),
                    child: const Text(
                      'Uma conta só, para todo mundo:\n\n'
                      '• Já é cliente AGROGEO? O app reconhece seu CPF e cria '
                      'seu acesso completo (fazendas e O.S.).\n'
                      '• Ainda não é? Sua conta sai na hora, com os Mapas de '
                      'Campo (GeoPDF offline com GPS) liberados.',
                      style: TextStyle(
                          fontSize: 13, height: 1.4, color: Colors.black87),
                    ),
                  ),
                  const SizedBox(height: 20),
                  TextFormField(
                    controller: _nomeController,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Nome completo',
                      prefixIcon:
                          Icon(Icons.badge_outlined, color: primaryColor),
                    ),
                    validator: (v) {
                      final t = v?.trim() ?? '';
                      if (t.isEmpty) return 'Informe seu nome.';
                      if (t.length < 3) return 'Nome muito curto.';
                      if (t.length > 120) return 'Nome muito longo.';
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _cpfController,
                    decoration: const InputDecoration(
                      labelText: 'CPF',
                      hintText: '000.000.000-00',
                      prefixIcon:
                          Icon(Icons.person_outline, color: primaryColor),
                    ),
                    keyboardType: TextInputType.number,
                    inputFormatters: [_cpfMask],
                    validator: (v) {
                      if (v == null || v.isEmpty) return 'Informe seu CPF.';
                      if (!_cpfValido(_cpfMask.getUnmaskedText())) {
                        return 'CPF inválido.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _telefoneController,
                    decoration: const InputDecoration(
                      labelText: 'Telefone / WhatsApp',
                      hintText: '(00) 00000-0000',
                      prefixIcon:
                          Icon(Icons.phone_outlined, color: primaryColor),
                    ),
                    keyboardType: TextInputType.phone,
                    inputFormatters: [_foneMask],
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) {
                        return 'Informe um telefone para contato.';
                      }
                      if (_foneMask.getUnmaskedText().length < 10) {
                        return 'Telefone incompleto.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'E-mail',
                      hintText: 'para recuperar a senha',
                      prefixIcon:
                          Icon(Icons.mail_outline, color: primaryColor),
                    ),
                    validator: (v) {
                      final t = v?.trim() ?? '';
                      if (t.isEmpty) return 'Informe seu e-mail.';
                      if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t)) {
                        return 'E-mail inválido.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _senhaController,
                    decoration: const InputDecoration(
                      labelText: 'Senha',
                      prefixIcon: Icon(Icons.lock_outline, color: primaryColor),
                    ),
                    obscureText: true,
                    validator: (v) {
                      if (v == null || v.isEmpty) return 'Crie uma senha.';
                      if (v.length < 6) {
                        return 'A senha deve ter no mínimo 6 caracteres.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _confirmaController,
                    decoration: const InputDecoration(
                      labelText: 'Confirmar senha',
                      prefixIcon:
                          Icon(Icons.lock_person_outlined, color: primaryColor),
                    ),
                    obscureText: true,
                    validator: (v) {
                      if (v != _senhaController.text) {
                        return 'As senhas não conferem.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 28),
                  _isLoading
                      ? const Center(
                          child:
                              CircularProgressIndicator(color: primaryColor))
                      : ElevatedButton(
                          onPressed: _criarConta,
                          child: const Text('Criar conta'),
                        ),
                  const SizedBox(height: 16),
                  const Text(
                    'Você entra no app com CPF e senha.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
