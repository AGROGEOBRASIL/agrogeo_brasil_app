// lib/screens/solicitar_analise_page.dart
//
// Formulário "Solicitar análise": qualquer usuário LOGADO (visitante ou
// cliente) pede uma análise do imóvel. Grava em `solicitacoesAnalise` no
// Firestore (uid do autor no doc — anti-spoof exigido pelas regras) com as
// flags de triagem lida/arquivada = false, no mesmo padrão da caixa de
// sugestões do site (sugestoesSite). Se o envio falhar (sem internet etc.),
// oferece o WhatsApp como alternativa.

import 'dart:developer' as developer;

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mask_text_input_formatter/mask_text_input_formatter.dart';
import 'package:url_launcher/url_launcher.dart';

class SolicitarAnalisePage extends StatefulWidget {
  const SolicitarAnalisePage({super.key});

  @override
  State<SolicitarAnalisePage> createState() => _SolicitarAnalisePageState();
}

class _SolicitarAnalisePageState extends State<SolicitarAnalisePage> {
  static const Color primaryColor = Color(0xFF4CAF50);
  static const Color backgroundColor = Color(0xFFE8F5E9);

  // Mesmo número usado no login (_openWhatsApp de login_page.dart).
  static const String _whatsAppNumero = '5593984144452';

  final _formKey = GlobalKey<FormState>();
  final _nomeController = TextEditingController();
  final _telefoneController = TextEditingController();
  final _municipioController = TextEditingController();
  final _imovelController = TextEditingController();
  final _mensagemController = TextEditingController();
  bool _isLoading = false;

  final _foneMask = MaskTextInputFormatter(
    mask: '(##) #####-####',
    filter: {"#": RegExp(r'[0-9]')},
  );

  @override
  void initState() {
    super.initState();
    _prefillNome();
  }

  Future<void> _prefillNome() async {
    final prefs = await SharedPreferences.getInstance();
    final nome = prefs.getString('clienteNome');
    if (mounted && nome != null && nome.isNotEmpty && nome != 'Cliente') {
      _nomeController.text = nome;
    }
  }

  @override
  void dispose() {
    _nomeController.dispose();
    _telefoneController.dispose();
    _municipioController.dispose();
    _imovelController.dispose();
    _mensagemController.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      _snackErro('Sessão expirada. Feche e abra o app novamente.');
      return;
    }

    setState(() => _isLoading = true);

    try {
      await FirebaseFirestore.instance.collection('solicitacoesAnalise').add({
        'uid': uid,
        'nome': _nomeController.text.trim(),
        'telefone': _telefoneController.text.trim(),
        'municipio': _municipioController.text.trim(),
        'imovel': _imovelController.text.trim(),
        'mensagem': _mensagemController.text.trim(),
        'origem': 'app',
        'criadoEm': FieldValue.serverTimestamp(),
        'lida': false,
        'arquivada': false,
      });

      if (!mounted) return;
      setState(() => _isLoading = false);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.check_circle, color: primaryColor, size: 28),
              SizedBox(width: 12),
              Expanded(child: Text('Solicitação enviada!')),
            ],
          ),
          content: const Text(
            'Recebemos seu pedido de análise. A equipe da AGROGEO BRASIL '
            'vai entrar em contato pelo telefone informado.',
            style: TextStyle(height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Fechar'),
            ),
          ],
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      developer.log('Falha ao enviar solicitação: $e',
          name: 'SolicitarAnalisePage');
      if (!mounted) return;
      setState(() => _isLoading = false);
      // Fallback: oferece o WhatsApp com a mensagem pronta.
      final tentarWhats = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Não foi possível enviar'),
          content: const Text(
            'Verifique sua conexão e tente de novo — ou envie a solicitação '
            'direto pelo WhatsApp da AGROGEO.',
            style: TextStyle(height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Tentar depois'),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.chat, size: 20),
              label: const Text('WhatsApp'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF25D366),
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      );
      if (tentarWhats == true) await _abrirWhatsApp();
    }
  }

  Future<void> _abrirWhatsApp() async {
    final texto = 'Olá! Quero solicitar uma análise do meu imóvel.\n'
        'Nome: ${_nomeController.text.trim()}\n'
        'Município: ${_municipioController.text.trim()}\n'
        'Imóvel/Fazenda: ${_imovelController.text.trim()}\n'
        '${_mensagemController.text.trim()}';
    final url = Uri.parse(
        'https://wa.me/$_whatsAppNumero?text=${Uri.encodeComponent(texto)}');
    try {
      if (await canLaunchUrl(url)) {
        await launchUrl(url, mode: LaunchMode.externalApplication);
      } else {
        _snackErro('Não foi possível abrir o WhatsApp.');
      }
    } catch (e) {
      _snackErro('Erro ao abrir WhatsApp: $e');
    }
  }

  void _snackErro(String msg) {
    if (!mounted) return;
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
          'Solicitar análise',
          style: TextStyle(color: primaryColor, fontWeight: FontWeight.bold),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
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
                    border:
                        Border.all(color: primaryColor.withValues(alpha: 0.3)),
                  ),
                  child: const Text(
                    'Análise gratuita: identificamos o que já existe sobre o '
                    'seu imóvel nos órgãos oficiais — CAR, CCIR, ITR, SIGEF, '
                    'titulação e muito mais.',
                    style: TextStyle(
                        fontSize: 13, height: 1.4, color: Colors.black87),
                  ),
                ),
                const SizedBox(height: 20),
                TextFormField(
                  controller: _nomeController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Seu nome',
                    prefixIcon: Icon(Icons.badge_outlined, color: primaryColor),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Informe seu nome.'
                      : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _telefoneController,
                  decoration: const InputDecoration(
                    labelText: 'Telefone / WhatsApp',
                    hintText: '(00) 00000-0000',
                    prefixIcon: Icon(Icons.phone_outlined, color: primaryColor),
                  ),
                  keyboardType: TextInputType.phone,
                  inputFormatters: [_foneMask],
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) {
                      return 'Informe um telefone para retorno.';
                    }
                    if (_foneMask.getUnmaskedText().length < 10) {
                      return 'Telefone incompleto.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _municipioController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Município / UF do imóvel',
                    prefixIcon:
                        Icon(Icons.location_on_outlined, color: primaryColor),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Informe o município.'
                      : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _imovelController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Nome da fazenda / imóvel (opcional)',
                    prefixIcon: Icon(Icons.agriculture, color: primaryColor),
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _mensagemController,
                  maxLines: 4,
                  maxLength: 1000,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'O que você precisa?',
                    hintText: 'Ex.: quero regularizar o CAR e saber a situação '
                        'da titulação do meu lote...',
                    alignLabelWithHint: true,
                    prefixIcon: Icon(Icons.edit_note, color: primaryColor),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Descreva o que você precisa.'
                      : null,
                ),
                const SizedBox(height: 20),
                _isLoading
                    ? const Center(
                        child: CircularProgressIndicator(color: primaryColor))
                    : ElevatedButton.icon(
                        onPressed: _enviar,
                        icon: const Icon(Icons.send),
                        label: const Text('Enviar solicitação'),
                      ),
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: _abrirWhatsApp,
                  icon: const Icon(Icons.chat,
                      size: 20, color: Color(0xFF25D366)),
                  label: const Text(
                    'Prefiro falar pelo WhatsApp',
                    style: TextStyle(color: Color(0xFF25D366)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
