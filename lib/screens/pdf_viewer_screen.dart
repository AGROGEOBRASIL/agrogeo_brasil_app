import 'package:flutter/material.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_filex/open_filex.dart';
import 'dart:io';
import 'dart:developer' as developer;
import 'package:flutter/services.dart';

class PDFViewerScreen extends StatefulWidget {
  final String pdfUrl;
  final String pdfTitle;
  final bool isFromFirebase;

  const PDFViewerScreen({
    super.key,
    required this.pdfUrl,
    required this.pdfTitle,
    this.isFromFirebase = false,
  });

  @override
  State<PDFViewerScreen> createState() => _PDFViewerScreenState();
}

class _PDFViewerScreenState extends State<PDFViewerScreen> {
  String? localPath;
  bool isLoading = true;
  String? errorMessage;
  double downloadProgress = 0.0;
  int currentPage = 0;
  int totalPages = 0;
  PDFViewController? pdfController;
  
  // Variáveis para download separado
  bool isDownloading = false;
  double downloadProgressForSave = 0.0;
  
  final Dio _dio = Dio();

  // MethodChannel para comunicação com código nativo Android
  static const platform = MethodChannel('agrogeo_brasil_app/downloads');

  @override
  void initState() {
    super.initState();
    _downloadAndSavePdf();
  }

  // Função para corrigir URLs do Firebase Storage
  String _corrigirUrlStorage(String url) {
    if (url.contains('painel-agrogeo.appspot.com')) {
      return url.replaceAll(
          'painel-agrogeo.appspot.com', 'painel-agrogeo.firebasestorage.app');
    }
    return url;
  }

  Future<void> _downloadAndSavePdf() async {
    try {
      setState(() {
        isLoading = true;
        downloadProgress = 0.0;
      });

      // Corrigir URL se necessário
      String urlCorrigida = _corrigirUrlStorage(widget.pdfUrl);
      
      // Obter diretório temporário
      final dir = await getTemporaryDirectory();
      final fileName = widget.pdfTitle.replaceAll(RegExp(r'[^\w\s\-\.]'), '_');
      final file = File('${dir.path}/$fileName.pdf');

      // Se o arquivo já existe, usar ele
      if (await file.exists()) {
        setState(() {
          localPath = file.path;
          isLoading = false;
        });
        return;
      }

      developer.log('Baixando PDF temporário: ${file.path}', name: 'PDFViewerScreen');

      // Baixar o arquivo para visualização
      await _dio.download(
        urlCorrigida,
        file.path,
        onReceiveProgress: (received, total) {
          if (total != -1 && mounted) {
            setState(() {
              downloadProgress = received / total;
            });
          }
        },
        options: Options(
          headers: {
            'Accept': '*/*',
          },
          responseType: ResponseType.bytes,
          followRedirects: true,
          validateStatus: (status) {
            return status! < 500;
          },
        ),
      );

      if (await file.exists()) {
        setState(() {
          localPath = file.path;
          isLoading = false;
        });
        developer.log('PDF carregado com sucesso para visualização', name: 'PDFViewerScreen');
      } else {
        throw Exception('Arquivo não foi baixado corretamente');
      }

    } catch (e) {
      developer.log('Erro ao baixar PDF: $e', name: 'PDFViewerScreen');
      setState(() {
        errorMessage = 'Erro ao carregar PDF: ${e.toString()}';
        isLoading = false;
      });
    }
  }

  // Salvar em Downloads usa MediaStore (Android 10+), que não exige
  // permissão de armazenamento; abaixo disso cai no diretório do app.
  // Nenhum pedido de permissão ampla (política de fotos/vídeos do Play).
  Future<bool> _checkAndRequestPermissions() async {
    return true;
  }

  Future<int> _getAndroidApiLevel() async {
    try {
      if (Platform.isAndroid) {
        // Método simples para obter versão do Android
        final result = await platform.invokeMethod('getAndroidApiLevel');
        return result as int;
      }
    } catch (e) {
      developer.log('Erro ao obter API level, usando fallback: $e', name: 'PDFViewerScreen');
    }
    // Fallback para Android 11 se não conseguir detectar
    return 30;
  }

  // Função para salvar usando MediaStore (Android 10+)
  Future<String?> _saveToMediaStore(String fileName, List<int> bytes) async {
    try {
      final result = await platform.invokeMethod('saveToDownloads', {
        'fileName': fileName,
        'bytes': bytes,
      });
      return result as String?;
    } catch (e) {
      developer.log('Erro ao salvar via MediaStore: $e', name: 'PDFViewerScreen');
      return null;
    }
  }

  // Função principal para salvar PDF - VERSÃO CORRIGIDA
  Future<void> _salvarPDFComPermissoes() async {
    if (isDownloading) return;

    setState(() {
      isDownloading = true;
      downloadProgressForSave = 0.0;
    });

    try {
      // 1. Verificar e solicitar permissões
      bool hasPermission = await _checkAndRequestPermissions();
      if (!hasPermission) {
        throw Exception('Permissões negadas. Por favor, permita o acesso ao armazenamento nas configurações do app.');
      }

      // 2. Preparar nome do arquivo
      String nomeArquivoLimpo = widget.pdfTitle
          .replaceAll(RegExp(r'[<>:"/\\|?*]'), '_')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      
      if (!nomeArquivoLimpo.toLowerCase().endsWith('.pdf')) {
        nomeArquivoLimpo += '.pdf';
      }

      developer.log('Preparando download: $nomeArquivoLimpo', name: 'PDFViewerScreen');

      // 3. Baixar arquivo em memória primeiro
      String urlCorrigida = _corrigirUrlStorage(widget.pdfUrl);
      
      final response = await _dio.get(
        urlCorrigida,
        options: Options(
          responseType: ResponseType.bytes,
          headers: {'Accept': '*/*'},
          followRedirects: true,
          validateStatus: (status) => status! < 500,
        ),
        onReceiveProgress: (received, total) {
          if (total != -1 && mounted) {
            setState(() {
              downloadProgressForSave = received / total;
            });
          }
        },
      );

      List<int> bytes = response.data;
      developer.log('Arquivo baixado em memória: ${bytes.length} bytes', name: 'PDFViewerScreen');

      // 4. Obter versão do Android e usar método apropriado
      int androidVersion = await _getAndroidApiLevel();
      String? savedPath;

      if (androidVersion >= 29) {
        // Android 10+ - usar MediaStore
        developer.log('Usando MediaStore para salvar', name: 'PDFViewerScreen');
        savedPath = await _saveToMediaStore(nomeArquivoLimpo, bytes);
      }

      // Fallback - tentar salvar diretamente
      if (savedPath == null) {
        developer.log('Tentando salvar diretamente', name: 'PDFViewerScreen');
        savedPath = await _saveDirectly(nomeArquivoLimpo, bytes);
      }

      if (savedPath != null) {
        developer.log('Arquivo salvo com sucesso: $savedPath', name: 'PDFViewerScreen');
        _showSuccessDialog(savedPath, nomeArquivoLimpo);
      } else {
        throw Exception('Não foi possível salvar o arquivo em nenhum local');
      }

    } catch (e) {
      developer.log('Erro durante o download: $e', name: 'PDFViewerScreen');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Erro ao salvar PDF:'),
                Text(e.toString(), style: TextStyle(fontSize: 12)),
              ],
            ),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 7),
            action: SnackBarAction(
              label: 'TENTAR NOVAMENTE',
              textColor: Colors.white,
              onPressed: () => _salvarPDFComPermissoes(),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          isDownloading = false;
          downloadProgressForSave = 0.0;
        });
      }
    }
  }

  // Método de fallback para salvar diretamente
  Future<String?> _saveDirectly(String fileName, List<int> bytes) async {
    try {
      // Lista de caminhos para tentar
      List<String> pathsToTry = [
        '/storage/emulated/0/Download',
        '/storage/emulated/0/Downloads',
        '/sdcard/Download',
        '/sdcard/Downloads',
      ];

      for (String basePath in pathsToTry) {
        try {
          final dir = Directory(basePath);
          if (await dir.exists()) {
            final filePath = '$basePath/$fileName';
            final file = File(filePath);
            await file.writeAsBytes(bytes);
            
            if (await file.exists()) {
              developer.log('Salvo com sucesso em: $filePath', name: 'PDFViewerScreen');
              return filePath;
            }
          }
        } catch (e) {
          developer.log('Falhou ao salvar em $basePath: $e', name: 'PDFViewerScreen');
          continue;
        }
      }

      // Último fallback - diretório do app
      final appDir = await getApplicationDocumentsDirectory();
      final filePath = '${appDir.path}/$fileName';
      final file = File(filePath);
      await file.writeAsBytes(bytes);
      
      if (await file.exists()) {
        return filePath;
      }
    } catch (e) {
      developer.log('Erro no fallback direto: $e', name: 'PDFViewerScreen');
    }
    
    return null;
  }

  void _showSuccessDialog(String filePath, String fileName) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.check_circle, color: Colors.green[700]),
            const SizedBox(width: 8),
            const Text('PDF Salvo!'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Arquivo salvo com sucesso:'),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.grey[100],
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                fileName,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Local: ${filePath.contains('/Android/') ? 'Pasta do App' : 'Downloads'}',
              style: TextStyle(fontSize: 12, color: Colors.grey[600]),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fechar'),
          ),
          TextButton(
            onPressed: () async {
              // Captura antes do gap assíncrono (contexto pode morrer no pop).
              final messenger = ScaffoldMessenger.of(context);
              Navigator.pop(context);
              await Clipboard.setData(ClipboardData(text: filePath));
              messenger.showSnackBar(
                const SnackBar(
                  content: Text('Caminho copiado!'),
                  backgroundColor: Colors.green,
                ),
              );
            },
            child: const Text('Copiar Caminho'),
          ),
          ElevatedButton(
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              Navigator.pop(context);
              try {
                final result = await OpenFilex.open(filePath);
                if (result.type != ResultType.done) {
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text('Arquivo salvo, mas não pode ser aberto automaticamente'),
                      backgroundColor: Colors.orange,
                    ),
                  );
                }
              } catch (e) {
                messenger.showSnackBar(
                  SnackBar(
                    content: Text('Arquivo salvo em: ${filePath.split('/').last}'),
                    backgroundColor: Colors.blue,
                  ),
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green[700],
              foregroundColor: Colors.white,
            ),
            child: const Text('Abrir'),
          ),
        ],
      ),
    );
  }

  // Função para ir para página específica
  void _goToPage() {
    showDialog(
      context: context,
      builder: (context) {
        final controller = TextEditingController();
        return AlertDialog(
          title: const Text('Ir para Página'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Digite o número da página (1-$totalPages):'),
              const SizedBox(height: 10),
              TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  hintText: 'Número da página',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
            TextButton(
              onPressed: () async {
                final pageNumber = int.tryParse(controller.text);
                if (pageNumber != null && pageNumber >= 1 && pageNumber <= totalPages) {
                  final navigator = Navigator.of(context);
                  await pdfController?.setPage(pageNumber - 1);
                  navigator.pop();
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Número inválido. Digite um valor entre 1 e $totalPages'),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              },
              child: const Text('Ir'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 1,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: Colors.black87),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              widget.pdfTitle.length > 25 
                  ? '${widget.pdfTitle.substring(0, 25)}...' 
                  : widget.pdfTitle,
              style: const TextStyle(
                color: Colors.black87,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (!isLoading && totalPages > 0)
              Text(
                'Página ${currentPage + 1} de $totalPages',
                style: const TextStyle(
                  color: Colors.black54,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
          ],
        ),
        centerTitle: true,
        actions: [
          // Botão de download
          IconButton(
            icon: isDownloading 
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      value: downloadProgressForSave > 0 ? downloadProgressForSave : null,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.green[700]!),
                    ),
                  )
                : const Icon(Icons.file_download, color: Colors.green),
            onPressed: isDownloading ? null : _salvarPDFComPermissoes,
            tooltip: isDownloading ? 'Baixando...' : 'Salvar PDF',
          ),
          // Menu de opções
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: Colors.black87),
            onSelected: (String value) async {
              switch (value) {
                case 'first_page':
                  if (pdfController != null && totalPages > 0) {
                    await pdfController!.setPage(0);
                  }
                  break;
                case 'last_page':
                  if (pdfController != null && totalPages > 0) {
                    await pdfController!.setPage(totalPages - 1);
                  }
                  break;
                case 'go_to_page':
                  if (totalPages > 0) {
                    _goToPage();
                  }
                  break;
                case 'test_permissions':
                  final messenger = ScaffoldMessenger.of(context);
                  bool hasPermission = await _checkAndRequestPermissions();
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(hasPermission ?
                        'Permissões OK ✅' :
                        'Permissões negadas ❌'),
                      backgroundColor: hasPermission ? Colors.green : Colors.red,
                    ),
                  );
                  break;
                case 'info':
                  showDialog(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('Informações do PDF'),
                      content: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Arquivo: ${widget.pdfTitle}'),
                          if (totalPages > 0) Text('Total de páginas: $totalPages'),
                          Text('Página atual: ${currentPage + 1}'),
                          const SizedBox(height: 10),
                          Text('URL: ${_corrigirUrlStorage(widget.pdfUrl)}', 
                               style: const TextStyle(fontSize: 12, color: Colors.grey)),
                        ],
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Fechar'),
                        ),
                      ],
                    ),
                  );
                  break;
              }
            },
            itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
              const PopupMenuItem<String>(
                value: 'first_page',
                child: ListTile(
                  leading: Icon(Icons.first_page),
                  title: Text('Primeira Página'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              const PopupMenuItem<String>(
                value: 'last_page',
                child: ListTile(
                  leading: Icon(Icons.last_page),
                  title: Text('Última Página'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              const PopupMenuItem<String>(
                value: 'go_to_page',
                child: ListTile(
                  leading: Icon(Icons.swap_vert),
                  title: Text('Ir para Página'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              const PopupMenuItem<String>(
                value: 'test_permissions',
                child: ListTile(
                  leading: Icon(Icons.security),
                  title: Text('Testar Permissões'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              const PopupMenuItem<String>(
                value: 'info',
                child: ListTile(
                  leading: Icon(Icons.info),
                  title: Text('Informações'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ],
      ),
      body: Stack(
        children: [
          if (!isLoading && localPath != null && errorMessage == null)
            PDFView(
              filePath: localPath!,
              enableSwipe: true,
              swipeHorizontal: false,
              autoSpacing: false,
              pageFling: true,
              pageSnap: true,
              fitPolicy: FitPolicy.BOTH,
              preventLinkNavigation: false,
              onViewCreated: (PDFViewController controller) {
                pdfController = controller;
              },
              onPageChanged: (int? page, int? total) {
                if (page != null && total != null && mounted) {
                  setState(() {
                    currentPage = page;
                    totalPages = total;
                  });
                }
              },
              onError: (error) {
                if (mounted) {
                  setState(() {
                    errorMessage = 'Erro ao carregar PDF: $error';
                  });
                }
              },
              onPageError: (page, error) {
                developer.log('Erro na página $page: $error', name: 'PDFViewerScreen');
              },
            ),
          
          // Indicador de carregamento
          if (isLoading)
            Container(
              color: Colors.white,
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircularProgressIndicator(
                      value: downloadProgress > 0 ? downloadProgress : null,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.green[700]!),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      downloadProgress > 0
                          ? 'Carregando PDF... ${(downloadProgress * 100).toStringAsFixed(0)}%'
                          : 'Carregando PDF...',
                      style: const TextStyle(fontSize: 16, color: Colors.black54),
                    ),
                  ],
                ),
              ),
            ),
          
          // Tela de erro
          if (errorMessage != null)
            Container(
              color: Colors.white,
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 64,
                      color: Colors.red[700],
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Erro ao carregar PDF',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Colors.red[700],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Text(
                        errorMessage!,
                        style: const TextStyle(fontSize: 14, color: Colors.black54),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton.icon(
                      icon: const Icon(Icons.refresh),
                      label: const Text('Tentar Novamente'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green[700],
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () {
                        setState(() {
                          errorMessage = null;
                          isLoading = true;
                        });
                        _downloadAndSavePdf();
                      },
                    ),
                    const SizedBox(height: 10),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Voltar'),
                    ),
                  ],
                ),
              ),
            ),

          // Indicador de download na parte inferior
          if (isDownloading)
            Positioned(
              bottom: 80,
              left: 0,
              right: 0,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
                decoration: BoxDecoration(
                  color: Colors.black87,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Salvando PDF...',
                      style: const TextStyle(color: Colors.white),
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: downloadProgressForSave,
                      backgroundColor: Colors.grey[700],
                      valueColor: const AlwaysStoppedAnimation<Color>(Colors.green),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${(downloadProgressForSave * 100).toStringAsFixed(0)}%',
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
      
      // FloatingActionButtons para navegação
      floatingActionButton: (!isLoading && pdfController != null && totalPages > 1)
          ? Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                FloatingActionButton(
                  heroTag: "previous_page",
                  mini: true,
                  backgroundColor: Colors.green[700],
                  onPressed: currentPage > 0
                      ? () async {
                          await pdfController!.setPage(currentPage - 1);
                        }
                      : null,
                  child: const Icon(Icons.navigate_before, color: Colors.white),
                  tooltip: 'Página anterior',
                ),
                const SizedBox(height: 10),
                FloatingActionButton(
                  heroTag: "next_page",
                  mini: true,
                  backgroundColor: Colors.green[700],
                  onPressed: currentPage < totalPages - 1
                      ? () async {
                          await pdfController!.setPage(currentPage + 1);
                        }
                      : null,
                  child: const Icon(Icons.navigate_next, color: Colors.white),
                  tooltip: 'Próxima página',
                ),
              ],
            )
          : null,
    );
  }
}