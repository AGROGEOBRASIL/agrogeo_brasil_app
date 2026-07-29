import 'package:flutter/material.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:mask_text_input_formatter/mask_text_input_formatter.dart';

class RecuperarSenhaPage extends StatefulWidget {
  const RecuperarSenhaPage({super.key});

  @override
  State<RecuperarSenhaPage> createState() => _RecuperarSenhaPageState();
}

class _RecuperarSenhaPageState extends State<RecuperarSenhaPage> {
  final _formKey = GlobalKey<FormState>();
  final _cpfController = TextEditingController();
  bool _isLoading = false;
  String? _message;
  bool _isSuccess = false;

  final _cpfMaskFormatter = MaskTextInputFormatter(
    mask: '###.###.###-##',
    filter: {"#": RegExp(r'[0-9]')},
  );

  @override
  void dispose() {
    _cpfController.dispose();
    super.dispose();
  }

  // Recuperação de senha automática por e-mail, via Cloud Function.
  //
  // Fluxo: o cliente informa só o CPF -> a Function `solicitarResetSenha`
  // (Admin SDK) gera o link de redefinição e o envia para o e-mail real do
  // cliente (clientes.emailContato). Sem WhatsApp, sem staff, e SEM leitura de
  // `clientes` pelo app -> compatível com a regra definitiva do Firestore.
  //
  // A resposta é sempre genérica (a Function não revela se o CPF existe).
  Future<void> _solicitarResetPorEmail() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isLoading = true;
      _message = null;
      _isSuccess = false;
    });

    final cpf = _cpfMaskFormatter.getUnmaskedText(); // só dígitos

    try {
      final callable = FirebaseFunctions.instanceFor(
              region: 'southamerica-east1')
          .httpsCallable('solicitarResetSenha');
      await callable.call<Map<String, dynamic>>({'cpf': cpf});

      setState(() {
        _isSuccess = true;
        _message =
            'Se o CPF estiver cadastrado, enviamos o link para o seu e-mail.\n'
            'Verifique a caixa de entrada e também o spam. O link expira em 1 hora.';
      });
      _showFeedbackSnackbar('Solicitação enviada!', isSuccess: true);
    } on FirebaseFunctionsException catch (e) {
      final msg = e.code == 'invalid-argument'
          ? 'CPF inválido. Confira e tente novamente.'
          : 'Não foi possível processar agora. Tente novamente em instantes.';
      setState(() {
        _isSuccess = false;
        _message = msg;
      });
      _showFeedbackSnackbar(msg, isSuccess: false);
    } catch (e) {
      setState(() {
        _isSuccess = false;
        _message = 'Erro inesperado. Verifique sua conexão e tente novamente.';
      });
      _showFeedbackSnackbar(_message!, isSuccess: false);
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  void _showFeedbackSnackbar(String message, {required bool isSuccess}) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(
                isSuccess ? Icons.check_circle : Icons.error,
                color: Colors.white,
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(message)),
            ],
          ),
          backgroundColor: isSuccess ? Colors.green : Colors.red,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
          duration: Duration(seconds: isSuccess ? 3 : 5),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    const primaryColor = Color(0xFF4CAF50);
    const backgroundColor = Color(0xFFE8F5E9);
    const textColor = Colors.black87;

    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: AppBar(
        title: const Text('Recuperar Senha'),
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
        elevation: 0,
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
                  Icon(
                    Icons.lock_reset,
                    size: 80,
                    color: primaryColor,
                  ),
                  const SizedBox(height: 32),
                  const Text(
                    'Esqueceu sua senha?',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Informe seu CPF e enviaremos o link de redefinição para o e-mail cadastrado.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, color: textColor),
                  ),
                  const SizedBox(height: 32),
                  TextFormField(
                    controller: _cpfController,
                    decoration: const InputDecoration(
                      labelText: 'CPF',
                      hintText: '000.000.000-00',
                      prefixIcon: Icon(Icons.person_outline, color: primaryColor),
                    ),
                    keyboardType: TextInputType.number,
                    inputFormatters: [_cpfMaskFormatter],
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Por favor, informe seu CPF.';
                      }
                      if (value.length != 14) {
                        return 'CPF inválido. Use o formato: 000.000.000-00';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 32),
                  _isLoading
                      ? const Center(
                          child: Column(
                            children: [
                              CircularProgressIndicator(color: primaryColor),
                              SizedBox(height: 16),
                              Text(
                                'Processando...',
                                style: TextStyle(color: textColor),
                              ),
                            ],
                          ),
                        )
                      : ElevatedButton.icon(
                          onPressed: _solicitarResetPorEmail,
                          icon: const Icon(Icons.send),
                          label: const Text('Enviar link por e-mail'),
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                          ),
                        ),
                  const SizedBox(height: 24),
                  // Card com informações adicionais
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.blue[50],
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.blue[200]!, width: 1),
                    ),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.info_outline, color: Colors.blue, size: 20),
                            SizedBox(width: 8),
                            Text(
                              'Importante',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.blue,
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 8),
                        Text(
                          '• O link vai para o e-mail cadastrado no seu CPF\n'
                          '• Verifique também a pasta de SPAM\n'
                          '• O link expira em 1 hora\n'
                          '• E-mail desatualizado? Fale com a Agrogeo: (93) 98414-4452',
                          style: TextStyle(fontSize: 13, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                  if (_message != null && !_isLoading)
                    Padding(
                      padding: const EdgeInsets.only(top: 24),
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: _isSuccess
                              ? Colors.green[50]
                              : Colors.red[50],
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _isSuccess
                                ? Colors.green[300]!
                                : Colors.red[300]!,
                            width: 1,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              _isSuccess ? Icons.check_circle : Icons.error,
                              color: _isSuccess ? Colors.green : Colors.red,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                _message!,
                                style: TextStyle(
                                  color: _isSuccess
                                      ? Colors.green[900]
                                      : Colors.red[900],
                                  fontSize: 14,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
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