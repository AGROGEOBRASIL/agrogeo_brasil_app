// lib/services/pdf_service.dart

import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';

class PdfService {
  static const platform = MethodChannel('agrogeo_brasil_app/downloads');

  /// Gerar um PDF de exemplo (relatório de OS)
  static Future<Uint8List> gerarRelatorioOS({
    required String numeroOS,
    required String cliente,
    required String fazenda,
    required String tipoServico,
    required DateTime dataServico,
    String? observacoes,
    List<String>? imagens,
  }) async {
    // Criar um novo documento PDF
    final PdfDocument document = PdfDocument();
    
    // Adicionar uma página
    final PdfPage page = document.pages.add();
    final PdfGraphics graphics = page.graphics;
    
    // Configurar fontes
    final PdfFont titleFont = PdfStandardFont(PdfFontFamily.helvetica, 20, style: PdfFontStyle.bold);
    final PdfFont headerFont = PdfStandardFont(PdfFontFamily.helvetica, 14, style: PdfFontStyle.bold);
    final PdfFont normalFont = PdfStandardFont(PdfFontFamily.helvetica, 12);
    
    double yPosition = 50;
    
    // Título do documento
    graphics.drawString(
      'RELATÓRIO DE ORDEM DE SERVIÇO',
      titleFont,
      bounds: Rect.fromLTWH(0, yPosition, page.getClientSize().width, 30),
      format: PdfStringFormat(alignment: PdfTextAlignment.center),
    );
    yPosition += 50;
    
    // Informações da OS
    graphics.drawString('OS Nº: $numeroOS', headerFont, bounds: Rect.fromLTWH(0, yPosition, 200, 20));
    yPosition += 25;
    
    graphics.drawString('Cliente: $cliente', normalFont, bounds: Rect.fromLTWH(0, yPosition, 400, 20));
    yPosition += 20;
    
    graphics.drawString('Fazenda: $fazenda', normalFont, bounds: Rect.fromLTWH(0, yPosition, 400, 20));
    yPosition += 20;
    
    graphics.drawString('Tipo de Serviço: $tipoServico', normalFont, bounds: Rect.fromLTWH(0, yPosition, 400, 20));
    yPosition += 20;
    
    graphics.drawString('Data do Serviço: ${dataServico.day}/${dataServico.month}/${dataServico.year}', 
                       normalFont, bounds: Rect.fromLTWH(0, yPosition, 400, 20));
    yPosition += 30;
    
    // Observações
    if (observacoes != null && observacoes.isNotEmpty) {
      graphics.drawString('Observações:', headerFont, bounds: Rect.fromLTWH(0, yPosition, 200, 20));
      yPosition += 20;
      
      graphics.drawString(observacoes, normalFont, 
                         bounds: Rect.fromLTWH(0, yPosition, page.getClientSize().width - 40, 100));
      yPosition += 120;
    }
    
    // Rodapé
    graphics.drawString(
      'Documento gerado automaticamente pelo App AGROGEO BRASIL',
      PdfStandardFont(PdfFontFamily.helvetica, 10),
      bounds: Rect.fromLTWH(0, page.getClientSize().height - 50, page.getClientSize().width, 20),
      format: PdfStringFormat(alignment: PdfTextAlignment.center),
    );
    
    // Salvar documento como bytes
    final List<int> bytes = await document.save();
    document.dispose();
    
    return Uint8List.fromList(bytes);
  }

  /// Salvar PDF no Downloads usando o método nativo
  static Future<String?> salvarPdfDownloads(Uint8List pdfBytes, String nomeArquivo) async {
    try {
      // Verificar permissões
      if (await _verificarPermissoes()) {
        final result = await platform.invokeMethod('saveToDownloads', {
          'fileName': nomeArquivo.endsWith('.pdf') ? nomeArquivo : '$nomeArquivo.pdf',
          'bytes': pdfBytes,
        });
        return result as String?;
      }
      return null;
    } on PlatformException catch (e) {
      debugPrint('Erro ao salvar PDF: ${e.message}');
      return null;
    }
  }

  /// Salvar e abrir PDF automaticamente
  static Future<bool> salvarEAbrirPdf(Uint8List pdfBytes, String nomeArquivo) async {
    try {
      if (await _verificarPermissoes()) {
        await platform.invokeMethod('saveAndOpenPdf', {
          'fileName': nomeArquivo.endsWith('.pdf') ? nomeArquivo : '$nomeArquivo.pdf',
          'bytes': pdfBytes,
        });
        return true;
      }
      return false;
    } on PlatformException catch (e) {
      debugPrint('Erro ao salvar e abrir PDF: ${e.message}');
      return false;
    }
  }

  /// Abrir PDF do Downloads
  static Future<bool> abrirPdfDownloads(String nomeArquivo) async {
    try {
      await platform.invokeMethod('openPdfFromDownloads', {
        'fileName': nomeArquivo.endsWith('.pdf') ? nomeArquivo : '$nomeArquivo.pdf',
      });
      return true;
    } on PlatformException catch (e) {
      debugPrint('Erro ao abrir PDF: ${e.message}');
      return false;
    }
  }

  /// Salvar em Downloads usa MediaStore, que não exige permissão de
  /// armazenamento (Android 10+). Sem pedidos de permissão ampla
  /// (política de fotos/vídeos do Google Play).
  static Future<bool> _verificarPermissoes() async {
    return true;
  }

  /// Widget para visualizar PDF dentro do app
  static Widget visualizadorPdf(Uint8List pdfBytes) {
    return SfPdfViewer.memory(
      pdfBytes,
      canShowScrollHead: true,
      canShowScrollStatus: true,
      enableDoubleTapZooming: true,
    );
  }

  /// Tela completa para visualizar PDF
  static void abrirTelaPdfViewer(BuildContext context, Uint8List pdfBytes, String titulo) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => PdfViewerScreen(
          pdfBytes: pdfBytes,
          titulo: titulo,
        ),
      ),
    );
  }
}

/// Tela dedicada para visualizar PDFs
class PdfViewerScreen extends StatelessWidget {
  final Uint8List pdfBytes;
  final String titulo;

  const PdfViewerScreen({
    super.key,
    required this.pdfBytes,
    required this.titulo,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(titulo),
        actions: [
          IconButton(
            icon: const Icon(Icons.download),
            onPressed: () async {
              final nomeArquivo = '${titulo.replaceAll(' ', '_')}_${DateTime.now().millisecondsSinceEpoch}.pdf';
              
              final sucesso = await PdfService.salvarPdfDownloads(pdfBytes, nomeArquivo);
              
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      sucesso != null 
                        ? 'PDF salvo em Downloads: $nomeArquivo'
                        : 'Erro ao salvar PDF',
                    ),
                    backgroundColor: sucesso != null ? Colors.green : Colors.red,
                  ),
                );
              }
            },
          ),
          IconButton(
            icon: const Icon(Icons.share),
            onPressed: () async {
              // Aqui você pode implementar compartilhamento
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Função de compartilhamento em desenvolvimento')),
              );
            },
          ),
        ],
      ),
      body: PdfService.visualizadorPdf(pdfBytes),
    );
  }
}

/// Exemplo de uso da classe PdfService
class ExemploPdfUsage {
  
  /// Gerar e salvar relatório de OS
  static Future<void> gerarRelatorioOS(BuildContext context) async {
    try {
      // Mostrar loading
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => const Center(
          child: CircularProgressIndicator(),
        ),
      );

      // Gerar PDF
      final pdfBytes = await PdfService.gerarRelatorioOS(
        numeroOS: 'OS-2024-001',
        cliente: 'João Silva',
        fazenda: 'Fazenda Santa Rita',
        tipoServico: 'Levantamento Topográfico',
        dataServico: DateTime.now(),
        observacoes: 'Serviço realizado conforme especificações técnicas.',
      );

      // Fechar loading
      if (context.mounted) Navigator.pop(context);

      // Salvar e abrir PDF
      final sucesso = await PdfService.salvarEAbrirPdf(
        pdfBytes, 
        'relatorio_os_001_${DateTime.now().millisecondsSinceEpoch}.pdf'
      );

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              sucesso 
                ? 'Relatório gerado e salvo com sucesso!'
                : 'Erro ao gerar relatório',
            ),
            backgroundColor: sucesso ? Colors.green : Colors.red,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        Navigator.pop(context); // Fechar loading se ainda estiver aberto
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erro: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  /// Visualizar PDF na tela
  static Future<void> visualizarPdfTela(BuildContext context) async {
    final pdfBytes = await PdfService.gerarRelatorioOS(
      numeroOS: 'OS-2024-002',
      cliente: 'Maria Santos',
      fazenda: 'Fazenda Boa Vista',
      tipoServico: 'Análise de Solo',
      dataServico: DateTime.now(),
    );

    if (context.mounted) {
      PdfService.abrirTelaPdfViewer(
        context, 
        pdfBytes, 
        'Relatório OS-2024-002'
      );
    }
  }
}