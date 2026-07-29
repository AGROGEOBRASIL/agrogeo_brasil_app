import 'package:flutter/material.dart';
import 'dart:developer' as developer;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mask_text_input_formatter/mask_text_input_formatter.dart';
import 'package:url_launcher/url_launcher.dart';

// Importe as suas páginas reais
import 'painel_page.dart';
import 'recuperar_senha_page.dart';
import 'cadastro_page.dart';
import '../services/acesso_usuario_service.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _cpfController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;

  final FirebaseAuth _auth = FirebaseAuth.instance;

  final _cpfMaskFormatter = MaskTextInputFormatter(
    mask: '###.###.###-##',
    filter: {"#": RegExp(r'[0-9]')},
  );

  @override
  void dispose() {
    _cpfController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  // Função para obter CPF sem máscara
  String _getUnmaskedCpf() {
    return _cpfMaskFormatter.getUnmaskedText();
  }

  Future<void> _signIn() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isLoading = true;
    });

    final unmaskedCpf = _getUnmaskedCpf(); // só dígitos
    final password = _passwordController.text;

    try {
      // 1) Login 100% DETERMINÍSTICO: o e-mail de Auth de todo cliente é
      //    "{cpf}@agrogeo.app" (contas normalizadas via normalizar-email-login.js).
      //    Nenhuma leitura de `clientes` ANTES do login -> compatível com a regra
      //    definitiva. O e-mail real do cliente fica em clientes.emailContato.
      final email = '$unmaskedCpf@agrogeo.app';
      await _auth.signInWithEmailAndPassword(email: email, password: password);

      // 2) JÁ AUTENTICADO: LIMPA qualquer sessão antiga antes de resolver o
      //    contexto do usuário ATUAL (cliente x gestor) por authUid.
      final uid = _auth.currentUser!.uid;
      final prefs = await SharedPreferences.getInstance();
      await AcessoUsuarioService.limparSessao(prefs);

      final dados = await AcessoUsuarioService.resolverAcesso(uid);
      await AcessoUsuarioService.salvar(dados);

      developer.log(
        'LOGIN_OK uid=$uid clienteDocId=${dados.clienteDocId} '
        'nome=${dados.clienteNome} isGestor=${dados.isGestor} '
        'modoAcesso=${dados.modoAcesso}',
        name: 'LoginPage',
      );

      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const PainelPage()),
        );
      }
    } on FirebaseAuthException catch (e) {
      final msg = (e.code == 'user-not-found' ||
              e.code == 'wrong-password' ||
              e.code == 'invalid-credential')
          ? 'CPF ou senha inválidos.'
          : (e.code == 'invalid-email')
              ? 'Erro interno: e-mail inválido associado ao CPF.'
              : 'Ocorreu um erro no login. Tente novamente.';
      _handleLoginError(msg);
    } catch (e) {
      _handleLoginError('Ocorreu um erro inesperado. Tente novamente.');
    } finally {
      if (mounted && _isLoading) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  // Dialog de "CPF não encontrado" (marketing/WhatsApp). Mantido no arquivo,
  // mas não é mais acionado: com o login direto, um CPF inexistente vira
  // `invalid-credential` no Auth (indistinguível de senha errada).
  // ignore: unused_element
  void _showCpfNotFoundDialog() {
    if (mounted) {
      setState(() {
        _isLoading = false;
      });

      showDialog(
        context: context,
        barrierDismissible: true,
        builder: (BuildContext context) {
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: Row(
              children: [
                Icon(Icons.info_outline, color: Colors.orange[700], size: 28),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'CPF não encontrado',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Entre em contato com a Agrogeo Brasil e descubra como podemos te ajudar a realizar o seu imóvel nos aspectos fundiário, ambiental e jurídico.',
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.5,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE8F5E9),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFF4CAF50).withValues(alpha: 0.3),
                        width: 1,
                      ),
                    ),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.check_circle,
                                color: Color(0xFF4CAF50), size: 20),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Análise gratuita',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF2E7D32),
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Identificamos o que já existe sobre o seu imóvel nos órgãos oficiais — CAR, CCIR, ITR, SIGEF, titulação e muito mais.',
                          style: TextStyle(fontSize: 13, height: 1.4),
                        ),
                        SizedBox(height: 12),
                        Row(
                          children: [
                            Icon(Icons.folder_special,
                                color: Color(0xFF4CAF50), size: 20),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Organização completa',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF2E7D32),
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Organizamos todos os documentos disponíveis da sua propriedade e deixamos tudo acessível na palma da sua mão, dentro do Painel Agrogeo.',
                          style: TextStyle(fontSize: 13, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Text(
                        '🌱',
                        style: TextStyle(fontSize: 20),
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Fale conosco e veja em que estágio está a sua documentação.',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF2E7D32),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text(
                  'Fechar',
                  style: TextStyle(color: Colors.grey),
                ),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  _openWhatsApp();
                },
                icon: const Icon(Icons.chat, size: 20),
                label: const Text('Falar com a Agrogeo'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF25D366), // WhatsApp green
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ],
          );
        },
      );
    }
  }

  // ✅ NOVO: Função para abrir WhatsApp
  Future<void> _openWhatsApp() async {
    // Número da Agrogeo Brasil
    const phoneNumber = '5593984144452'; // (93) 98414-4452
    const message = 'Olá! Gostaria de saber mais sobre os serviços da Agrogeo Brasil.';
    
    final whatsappUrl = Uri.parse(
      'https://wa.me/$phoneNumber?text=${Uri.encodeComponent(message)}',
    );

    try {
      if (await canLaunchUrl(whatsappUrl)) {
        await launchUrl(
          whatsappUrl,
          mode: LaunchMode.externalApplication,
        );
      } else {
        if (mounted) {
          _showErrorSnackbar('Não foi possível abrir o WhatsApp');
        }
      }
    } catch (e) {
      if (mounted) {
        _showErrorSnackbar('Erro ao abrir WhatsApp: $e');
      }
    }
  }

  void _handleLoginError(String message) {
    if (mounted) {
      setState(() {
        _isLoading = false;
      });
      _showErrorSnackbar(message);
    }
  }

  void _showErrorSnackbar(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      );
    }
  }

  void _goToForgotPassword() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const RecuperarSenhaPage()),
    );
  }

  // CRIAR CONTA — caminho ÚNICO (substituiu o antigo "Primeiro acesso"):
  // a tela reconhece sozinha se o CPF é de cliente (cria o acesso vinculado)
  // ou não (cria conta de visitante com os Mapas de Campo). Sem duplicidade.
  void _goToCadastro() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const CadastroPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    const primaryColor = Color(0xFF4CAF50);
    const secondaryColor = Color(0xFFFFEB3B);
    const backgroundColor = Color(0xFFE8F5E9);
    const textColor = Colors.black87;

    return Scaffold(
      backgroundColor: backgroundColor,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32.0),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  RichText(
                    textAlign: TextAlign.center,
                    text: const TextSpan(
                      style: TextStyle(
                          fontSize: 40,
                          fontWeight: FontWeight.bold,
                          height: 1.2),
                      children: [
                        TextSpan(
                            text: 'AGROGEO\n',
                            style: TextStyle(color: primaryColor)),
                        TextSpan(
                            text: 'BRASIL',
                            style: TextStyle(color: secondaryColor)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'Entre em sua conta da AGROGEO',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, color: textColor),
                  ),
                  const SizedBox(height: 32),
                  TextFormField(
                    controller: _cpfController,
                    decoration: InputDecoration(
                      labelText: 'CPF',
                      hintText: '000.000.000-00',
                      prefixIcon:
                          const Icon(Icons.person_outline, color: primaryColor),
                    ),
                    keyboardType: TextInputType.number,
                    inputFormatters: [_cpfMaskFormatter],
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Por favor, informe seu CPF.';
                      }
                      if (value.length != 14) {
                        return 'CPF inválido.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _passwordController,
                    decoration: InputDecoration(
                      labelText: 'Senha',
                      prefixIcon:
                          const Icon(Icons.lock_outline, color: primaryColor),
                    ),
                    obscureText: true,
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Por favor, informe sua senha.';
                      }
                      if (value.length < 6) {
                        return 'A senha deve ter no mínimo 6 caracteres.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 24),
                  Center(
                    child: TextButton(
                      onPressed: _isLoading ? null : _goToForgotPassword,
                      child: const Text('Esqueci minha senha',
                          style: TextStyle(color: primaryColor)),
                    ),
                  ),
                  const SizedBox(height: 24),
                  _isLoading
                      ? const Center(
                          child: CircularProgressIndicator(color: primaryColor))
                      : ElevatedButton(
                          onPressed: _signIn,
                          child: const Text('Entrar'),
                        ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: _isLoading ? null : _goToCadastro,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: primaryColor,
                      side: const BorderSide(color: primaryColor),
                    ),
                    child: const Text('Criar minha conta'),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'v1.0.3',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Já tem login? Entre com CPF e senha.\n'
                    'Primeira vez no app (cliente ou não)? Toque em '
                    '"Criar minha conta".',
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