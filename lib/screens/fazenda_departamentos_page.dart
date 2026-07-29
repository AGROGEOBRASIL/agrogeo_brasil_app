// lib/screens/fazenda_departamentos_page.dart
import 'package:flutter/material.dart';
import 'ordens_servico_departamento_page.dart';
import 'situacao_fazenda_page.dart';
import 'acordos_e_pagamentos.dart';
import '../modules/geopdf/screens/geopdf_list_page.dart';
import '../models/acesso_contexto.dart';

class FazendaDepartamentosPage extends StatelessWidget {
  final String nomeCliente;
  final String nomeFazenda;

  // Contexto de acesso (cliente por padrão; gestor quando aberto pela lista
  // de fazendas vinculadas). Aditivo — não afeta o fluxo do cliente comum.
  final AcessoContexto acesso;

  const FazendaDepartamentosPage({
    super.key,
    required this.nomeCliente,
    required this.nomeFazenda,
    this.acesso = const AcessoContexto.cliente(),
  });

  static const Color agrogeoGreen = Color(0xFF388E3C);
  static const Color brasilYellow = Color(0xFFFFD600);
  static const Color backgroundGradientStart = Color(0xFFFFFFFF);
  static const Color backgroundGradientEnd = Color(0xFFE8F5E9);

  void _navegarParaListaOS(BuildContext context, String departamento) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => OrdensServicoDepartamentoPage(
          nomeCliente: nomeCliente,
          nomeFazenda: nomeFazenda,
          departamento: departamento,
          acesso: acesso,
        ),
      ),
    );
  }

  void _navegarParaSituacaoFazenda(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => SituacaoFazendaPage(
          nomeCliente: nomeCliente,
          nomeFazenda: nomeFazenda,
          acesso: acesso,
        ),
      ),
    );
  }

  void _navegarParaAcordosPagamentos(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => AcordosPagamentosPage(
          nomeCliente: nomeCliente,
          nomeFazenda: nomeFazenda,
          acesso: acesso,
        ),
      ),
    );
  }

  void _navegarParaMapasDeCampo(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const GeoPdfListPage(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final bool telaBaixa = media.size.height < 720;
    final bool telaMuitoBaixa = media.size.height < 620;

    final double horizontalPadding = media.size.width < 360 ? 14 : 20;
    final double tituloFazendaFonte = telaMuitoBaixa ? 20 : (telaBaixa ? 23 : 28);
    final double espacamentoTitulo = telaMuitoBaixa ? 14 : (telaBaixa ? 22 : 36);
    final double espacamentoBotoes = telaMuitoBaixa ? 10 : (telaBaixa ? 12 : 18);
    final double botaoVerticalPadding = telaMuitoBaixa ? 10 : (telaBaixa ? 13 : 18);
    final double botaoFonte = telaMuitoBaixa ? 15 : (telaBaixa ? 16 : 18);
    final double iconeTamanho = telaMuitoBaixa ? 22 : (telaBaixa ? 24 : 28);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: RichText(
          textAlign: TextAlign.center,
          text: const TextSpan(
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              height: 1.1,
            ),
            children: [
              TextSpan(
                text: 'AGROGEO\n',
                style: TextStyle(color: agrogeoGreen),
              ),
              TextSpan(
                text: 'BRASIL',
                style: TextStyle(color: brasilYellow),
              ),
            ],
          ),
        ),
        centerTitle: true,
        iconTheme: const IconThemeData(color: agrogeoGreen),
      ),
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
          top: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  12,
                  horizontalPadding,
                  24 + media.padding.bottom,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.start,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        nomeFazenda,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: tituloFazendaFonte,
                          fontWeight: FontWeight.bold,
                          color: agrogeoGreen,
                          height: 1.1,
                        ),
                      ),
                      SizedBox(height: espacamentoTitulo),
                      _buildDepartmentButton(
                        icon: Icons.eco,
                        text: 'Ambiental',
                        verticalPadding: botaoVerticalPadding,
                        fontSize: botaoFonte,
                        iconSize: iconeTamanho,
                        onPressed: () => _navegarParaListaOS(context, 'Ambiental'),
                      ),
                      SizedBox(height: espacamentoBotoes),
                      _buildDepartmentButton(
                        icon: Icons.warning_amber_rounded,
                        text: 'Fundiário',
                        verticalPadding: botaoVerticalPadding,
                        fontSize: botaoFonte,
                        iconSize: iconeTamanho,
                        onPressed: () => _navegarParaListaOS(context, 'Fundiário'),
                      ),
                      SizedBox(height: espacamentoBotoes),
                      _buildDepartmentButton(
                        icon: Icons.assignment,
                        text: 'Fiscal e Jurídico',
                        verticalPadding: botaoVerticalPadding,
                        fontSize: botaoFonte,
                        iconSize: iconeTamanho,
                        onPressed: () => _navegarParaListaOS(context, 'Fiscal e Jurídico'),
                      ),
                      SizedBox(height: espacamentoBotoes),
                      _buildDepartmentButton(
                        icon: Icons.account_balance,
                        text: 'Bancos',
                        verticalPadding: botaoVerticalPadding,
                        fontSize: botaoFonte,
                        iconSize: iconeTamanho,
                        onPressed: () => _navegarParaListaOS(context, 'Bancos'),
                      ),
                      SizedBox(height: espacamentoBotoes),
                      _buildDepartmentButton(
                        icon: Icons.verified,
                        text: 'Situação da $nomeFazenda',
                        verticalPadding: botaoVerticalPadding,
                        fontSize: botaoFonte,
                        iconSize: iconeTamanho,
                        onPressed: () => _navegarParaSituacaoFazenda(context),
                      ),
                      SizedBox(height: espacamentoBotoes),
                      _buildDepartmentButton(
                        icon: Icons.payments,
                        text: 'Acordos e Pagamentos',
                        verticalPadding: botaoVerticalPadding,
                        fontSize: botaoFonte,
                        iconSize: iconeTamanho,
                        onPressed: () => _navegarParaAcordosPagamentos(context),
                      ),
                      SizedBox(height: espacamentoBotoes),
                      _buildDepartmentButton(
                        icon: Icons.map,
                        text: 'Mapas de Campo',
                        verticalPadding: botaoVerticalPadding,
                        fontSize: botaoFonte,
                        iconSize: iconeTamanho,
                        onPressed: () => _navegarParaMapasDeCampo(context),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildDepartmentButton({
    required IconData icon,
    required String text,
    required VoidCallback onPressed,
    required double verticalPadding,
    required double fontSize,
    required double iconSize,
  }) {
    const Color buttonTextColor = Colors.white;

    return ElevatedButton.icon(
      icon: Icon(icon, color: buttonTextColor, size: iconSize),
      label: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.bold,
          color: buttonTextColor,
          height: 1.15,
        ),
        overflow: TextOverflow.ellipsis,
        maxLines: 2,
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: agrogeoGreen,
        padding: EdgeInsets.symmetric(
          vertical: verticalPadding,
          horizontal: 14,
        ),
        minimumSize: const Size.fromHeight(48),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        elevation: 4,
        shadowColor: Colors.black.withOpacity(0.3),
      ),
      onPressed: onPressed,
    );
  }
}
