import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:mask_text_input_formatter/mask_text_input_formatter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Página de destino após criar o acesso.
import 'painel_page.dart';
import 'cadastro_page.dart';

// ============================================================================
// PrimeiroAcessoPage — "Primeiro acesso" (criação de login do cliente)
// ----------------------------------------------------------------------------
// NÃO lê nem escreve `clientes` diretamente (a regra definitiva bloqueia isso
// para quem não está logado). Todo o trabalho é feito no servidor pela Cloud
// Function `criarAcessoCliente` (Admin SDK), na região southamerica-east1:
//
//   app  --( cpf, emailContato, senha )-->  criarAcessoCliente
//        <--------- { ok, nome } -----------
//   app  --( login {cpf}@agrogeo.app + senha )-->  entra no painel
//
// A função:
//   - exige que o CPF já exista como cliente (cadastrado pela staff);
//   - se o cliente já tiver login -> erro "already-exists";
//   - senão cria a conta {cpf}@agrogeo.app e grava authUid/email/emailContato.
// ============================================================================
class PrimeiroAcessoPage extends StatefulWidget {
  const PrimeiroAcessoPage({super.key});

  @override
  State<PrimeiroAcessoPage> createState() => _PrimeiroAcessoPageState();
}

class _PrimeiroAcessoPageState extends State<PrimeiroAcessoPage> {
  final _formKey = GlobalKey<FormState>();
  final _cpfController = TextEditingController();
  final _emailController =
      TextEditingController(); // Email do formulário (contato)
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _isLoading = false;

  final FirebaseAuth _auth = FirebaseAuth.instance;

  // Mesma região das outras callables do projeto.
  final FirebaseFunctions _functions =
      FirebaseFunctions.instanceFor(region: 'southamerica-east1');

  final _cpfMaskFormatter = MaskTextInputFormatter(
    mask: '###.###.###-##',
    filter: {"#": RegExp(r'[0-9]')},
  );

  @override
  void dispose() {
    _cpfController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  String _getUnmaskedCpf() {
    return _cpfMaskFormatter.getUnmaskedText();
  }

  Future<void> _register() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isLoading = true;
    });

    final unmaskedCpf = _getUnmaskedCpf();
    final emailContato = _emailController.text.trim(); // e-mail real (contato)
    final password = _passwordController.text;
    // E-mail de LOGIN sempre determinístico ({cpf}@agrogeo.app).
    final loginEmail = '$unmaskedCpf@agrogeo.app';

    try {
      // 1) Servidor cria/vincula o acesso (valida CPF, cria conta, grava doc).
      final callable = _functions.httpsCallable('criarAcessoCliente');
      final result = await callable.call<Map<String, dynamic>>({
        'cpf': unmaskedCpf,
        'emailContato': emailContato,
        'senha': password,
      });

      final data = Map<String, dynamic>.from(result.data);
      final clientName = (data['nome'] as String?)?.trim() ?? 'Cliente';

      // 2) Já com a conta criada no servidor, autentica no app.
      await _auth.signInWithEmailAndPassword(
        email: loginEmail,
        password: password,
      );

      // 3) Guarda dados locais úteis para o painel.
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('clienteNome', clientName);
      final uid = _auth.currentUser?.uid;
      if (uid != null) {
        await prefs.setString('clienteDocId', uid);
      }

      // 4) Entra no painel.
      if (mounted) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (context) => const PainelPage()),
          (Route<dynamic> route) => false,
        );
      }
    } on FirebaseFunctionsException catch (e) {
      // Erros vindos da Cloud Function (mensagens explícitas para o usuário).
      switch (e.code) {
        case 'not-found':
          // CPF não vinculado a nenhum cliente AGROGEO -> oferece contato.
          _showContactSupportDialog();
          break;
        case 'already-exists':
          _showErrorSnackbar(
              'Este CPF já possui acesso. Faça login ou use "Esqueci minha senha".');
          break;
        case 'invalid-argument':
          _showErrorSnackbar(e.message ??
              'Dados inválidos. Confira o CPF, o e-mail e a senha (mín. 6 caracteres).');
          break;
        default:
          _showErrorSnackbar(
              'Não foi possível criar seu acesso agora. Tente novamente.');
      }
    } on FirebaseAuthException catch (e) {
      // A criação no servidor deu certo, mas o login logo em seguida falhou.
      String message;
      if (e.code == 'wrong-password' || e.code == 'invalid-credential') {
        message =
            'Acesso criado, mas houve um problema ao entrar. Use a tela de login com seu CPF e senha.';
      } else if (e.code == 'user-not-found') {
        message =
            'Acesso criado, mas não foi possível entrar automaticamente. Tente pela tela de login.';
      } else if (e.code == 'invalid-email') {
        message = 'CPF inválido para login.';
      } else {
        message =
            'Acesso criado, mas houve um problema ao entrar. Tente pela tela de login.';
      }
      _showErrorSnackbar(message);
    } catch (e) {
      _showErrorSnackbar('Ocorreu um erro inesperado. Tente novamente.');
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  void _showErrorSnackbar(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // CPF sem cadastro de CLIENTE: esta tela é só para quem a AGROGEO já
  // cadastrou no painel. Quem não é cliente é direcionado ao AUTOCADASTRO
  // (CadastroPage) — conta grátis com Mapas de Campo, sem aprovação.
  void _showContactSupportDialog() {
    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('CPF não é de cliente'),
        content: const Text(
            'Este CPF ainda não está vinculado a nenhum cliente AGROGEO '
            'BRASIL — esta tela é o primeiro acesso de quem já é cliente.\n\n'
            'Você pode criar uma conta gratuita agora mesmo e usar os Mapas '
            'de Campo (GPS offline), ou falar com a gente.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Fechar'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.of(context).pop();
              final Uri whatsappUri = Uri.parse('https://wa.me/5593984144452');
              if (await canLaunchUrl(whatsappUri)) {
                await launchUrl(whatsappUri,
                    mode: LaunchMode.externalApplication);
              } else {
                _showErrorSnackbar('Não foi possível abrir o WhatsApp.');
              }
            },
            child: const Text('Falar com a AGROGEO'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF4CAF50),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.of(context).pop();
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (context) => const CadastroPage()),
              );
            },
            child: const Text('Criar conta grátis'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const primaryColor = Color(0xFF4CAF50);
    const backgroundColor = Color(0xFFE8F5E9);
    const textColor = Colors.black87;

    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: AppBar(
        // "Cadastro" no título confundia: quem não é cliente vinha parar aqui
        // em vez de "Criar conta". Esta tela é SÓ do cliente já cadastrado.
        title: const Text('Primeiro acesso do cliente'),
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
      ),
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
                  const Text(
                    'Preencha os dados para criar seu acesso',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 18,
                        color: textColor,
                        fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(height: 32),
                  TextFormField(
                    controller: _cpfController,
                    decoration: const InputDecoration(
                      labelText: 'CPF',
                      hintText: '000.000.000-00',
                      prefixIcon:
                          Icon(Icons.person_outline, color: primaryColor),
                    ),
                    keyboardType: TextInputType.number,
                    inputFormatters: [_cpfMaskFormatter],
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Por favor, informe seu CPF.';
                      }
                      if (_cpfMaskFormatter.getUnmaskedText().length != 11 &&
                          value.isNotEmpty) {
                        return 'CPF inválido.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _emailController,
                    decoration: const InputDecoration(
                      labelText: 'Email de Contato',
                      prefixIcon:
                          Icon(Icons.email_outlined, color: primaryColor),
                    ),
                    keyboardType: TextInputType.emailAddress,
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Por favor, informe seu email de contato.';
                      }
                      if (!RegExp(r'^[^@]+@[^@]+\.[^@]+$').hasMatch(value)) {
                        return 'Por favor, informe um email válido.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _passwordController,
                    decoration: const InputDecoration(
                      labelText: 'Senha',
                      prefixIcon: Icon(Icons.lock_outline, color: primaryColor),
                    ),
                    obscureText: true,
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Por favor, informe uma senha.';
                      }
                      if (value.length < 6) {
                        return 'A senha deve ter no mínimo 6 caracteres.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _confirmPasswordController,
                    decoration: const InputDecoration(
                      labelText: 'Confirmar Senha',
                      prefixIcon: Icon(Icons.lock_outline, color: primaryColor),
                    ),
                    obscureText: true,
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Por favor, confirme sua senha.';
                      }
                      if (value != _passwordController.text) {
                        return 'As senhas não coincidem.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 32),
                  _isLoading
                      ? const Center(
                          child: CircularProgressIndicator(color: primaryColor))
                      : ElevatedButton(
                          style: ElevatedButton.styleFrom(
                              backgroundColor: primaryColor,
                              foregroundColor: Colors.white,
                              padding:
                                  const EdgeInsets.symmetric(vertical: 16)),
                          onPressed: _register,
                          child: const Text('CRIAR ACESSO'),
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
