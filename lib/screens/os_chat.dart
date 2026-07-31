import 'dart:io';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:agrogeo_brasil_app_main/services/fcm_service.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_filex/open_filex.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:developer' as developer;
import 'package:agrogeo_brasil_app_main/screens/pdf_viewer_screen.dart'; // IMPORT PARA VISUALIZAR PDF
import 'package:agrogeo_brasil_app_main/utils/mime_utils.dart';

class ChatMessage {
  final String id;
  final String text;
  final String senderId;
  final String senderName;
  final String senderType;
  final Timestamp timestamp;
  final String? fileUrl;
  final String? fileName;
  final String? fileType;
  final String type;

  ChatMessage({
    required this.id,
    required this.text,
    required this.senderId,
    required this.senderName,
    required this.senderType,
    required this.timestamp,
    this.fileUrl,
    this.fileName,
    this.fileType,
    required this.type,
  });

  factory ChatMessage.fromFirestore(DocumentSnapshot doc) {
    Map data = doc.data() as Map<String, dynamic>;
    return ChatMessage(
      id: doc.id,
      text: data['text'] ?? '',
      senderId: data['senderId'] ?? 'unknown_id',
      senderName: data['senderName'] ?? 'Desconhecido',
      senderType: data['senderType'] ?? 'interno',
      timestamp: data['timestamp'] ?? Timestamp.now(),
      fileUrl: data['fileURL'],
      fileName: data['fileName'],
      fileType: data['fileType'],
      type: data['type'] ?? 'text',
    );
  }
}

class OsChatScreen extends StatefulWidget {
  final String osId;
  final String osTitle;
  final String clienteNome;
  final String nomeFazenda;
  // 'cliente' (padrão) ou 'gestor' — define senderType/senderName no envio.
  final String modoAcesso;

  const OsChatScreen({
    super.key,
    required this.osId,
    required this.osTitle,
    required this.clienteNome,
    required this.nomeFazenda,
    this.modoAcesso = 'cliente',
  });

  @override
  State<OsChatScreen> createState() => _OsChatScreenState();
}

class _OsChatScreenState extends State<OsChatScreen> {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FCMService _fcmService = FCMService();
  final Dio _dio = Dio();

  // FocusNode para controlar o foco do TextField
  final FocusNode _focusNode = FocusNode();

  // Variáveis para upload de arquivos
  PlatformFile? _selectedFile;
  bool _isUploading = false;
  String _uploadProgress = '';
  bool _isDownloading = false;
  String _downloadingFile = '';

  // Nome do gestor (carregado das prefs quando modoAcesso == 'gestor').
  String? _gestorNome;

  bool get _ehGestor => widget.modoAcesso == 'gestor';

  String get _currentUserId {
    return FirebaseAuth.instance.currentUser?.uid ?? "ID_USUARIO_NAO_LOGADO";
  }

  String get _currentUserName {
    if (_ehGestor) {
      final nome = (_gestorNome ?? '').trim();
      if (nome.isNotEmpty) return nome;
      return 'Gestor';
    }
    return FirebaseAuth.instance.currentUser?.displayName ?? "Usuário App";
  }

  String get _currentUserType => _ehGestor ? "gestor" : "cliente";

  @override
  void initState() {
    super.initState();

    // Gestor: carrega o nome salvo no login para assinar as mensagens.
    if (_ehGestor) {
      SharedPreferences.getInstance().then((prefs) {
        if (mounted) {
          setState(() => _gestorNome = prefs.getString('clienteNome'));
        }
      });
    }

    // Inicializa FCM
    _fcmService.inicializarNotificacoes();

    // Salva token FCM para esta OS (implementação simplificada)
    _salvarTokenParaOS();

    // Marca mensagens como lidas quando o chat é aberto
    _marcarMensagensComoLidas();

    _textController.addListener(() {
      if (mounted) {
        setState(() {});
      }
    });

    // Adiciona listener para rolar para baixo quando o teclado abrir
    _focusNode.addListener(() {
      if (_focusNode.hasFocus) {
        Future.delayed(const Duration(milliseconds: 300), () {
          _scrollToBottom();
        });
      }
    });
  }

  // Método simplificado para salvar token para a OS
  Future<void> _salvarTokenParaOS() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        // Atualiza a OS para indicar que este usuário está inscrito nas notificações
        await FirebaseFirestore.instance
            .collection('ordensServico')
            .doc(widget.osId)
            .update({
          'usuariosInscritos': FieldValue.arrayUnion([user.uid]),
        });
      }
    } catch (e) {
      // Erro ao salvar token para OS
      debugPrint('Erro ao salvar token para OS: $e');
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    if (_scrollController.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  Future<void> _marcarMensagensComoLidas() async {
    try {
      // Busca mensagens não lidas enviadas por outros usuários
      final querySnapshot = await FirebaseFirestore.instance
          .collection("ordensServico")
          .doc(widget.osId)
          .collection("mensagens")
          .where("senderId", isNotEqualTo: _currentUserId)
          .get();

      // Marca cada mensagem como lida, mas apenas se não estiver lida
      for (var doc in querySnapshot.docs) {
        // Verifica se a mensagem já está lida antes de atualizar
        if (doc.data()['lida'] != true) {
          await FirebaseFirestore.instance
              .collection("ordensServico")
              .doc(widget.osId)
              .collection("mensagens")
              .doc(doc.id)
              .update({"lida": true});

          // Se existir referência à mensagem global, atualiza lá também
          if (doc.data().containsKey('globalMsgId')) {
            final String? globalMsgId = doc.data()['globalMsgId'] as String?;
            if (globalMsgId != null) {
              await FirebaseFirestore.instance
                  .collection("mensagens")
                  .doc(globalMsgId)
                  .update({"lida": true});
            }
          }
        }
      }
    } catch (e) {
      debugPrint("Erro ao marcar mensagens como lidas: $e");
    }
  }

  // Função para corrigir URLs do Storage
  String _corrigirUrlStorage(String url) {
    if (url.contains('painel-agrogeo.appspot.com')) {
      return url.replaceAll(
          'painel-agrogeo.appspot.com', 'painel-agrogeo.firebasestorage.app');
    }
    return url;
  }

  /// Sobe o anexo SOMENTE no layout novo por identificadores
  /// (clientesApp/{clienteUid da O.S.}/ordens/{osId}/mensagens/{messageId}/),
  /// que as regras validam por vínculo real. O layout legado por nome fica
  /// apenas para LEITURA de anexos antigos — o app não escreve mais nele
  /// (era o furo de upload cruzado documentado no Prompt 1).
  Future<Reference> _uploadAnexo({
    required String messageId,
    required String fileName,
    required String osClienteUid,
  }) async {
    if (osClienteUid.isEmpty) {
      throw Exception(
          'Esta O.S. ainda não tem vínculo de conta (clienteUid) — o anexo '
          'não pode ser enviado. Envie a mensagem de texto ou fale com a '
          'AGROGEO para vincular a O.S. à sua conta.');
    }
    final ref = FirebaseStorage.instance.ref().child(
        'clientesApp/$osClienteUid/ordens/${widget.osId}/mensagens/$messageId/$fileName');
    try {
      await _executarUpload(ref, fileName);
    } on FirebaseException catch (e) {
      if (e.code == 'unauthorized' || e.code == 'permission-denied') {
        // Regras novas do Storage ainda não publicadas ou vínculo inválido.
        throw Exception(
            'O envio de anexos está temporariamente indisponível '
            '(atualização do servidor em andamento). Envie a mensagem de '
            'texto e tente o anexo mais tarde.');
      }
      rethrow;
    }
    return ref;
  }

  Future<void> _executarUpload(Reference ref, String fileName) async {
    final metadata = SettableMetadata(contentType: mimeParaArquivo(fileName));
    UploadTask uploadTask;
    if (kIsWeb) {
      if (_selectedFile!.bytes == null) {
        throw Exception("Arquivo sem dados para upload");
      }
      uploadTask = ref.putData(_selectedFile!.bytes!, metadata);
    } else {
      if (_selectedFile!.path == null) {
        throw Exception("Caminho do arquivo não disponível");
      }
      uploadTask = ref.putFile(File(_selectedFile!.path!), metadata);
    }

    uploadTask.snapshotEvents.listen((TaskSnapshot snapshot) {
      if (snapshot.totalBytes <= 0) return;
      final progress = (snapshot.bytesTransferred / snapshot.totalBytes) * 100;
      if (mounted) {
        setState(() {
          _uploadProgress = 'Enviando: ${progress.toStringAsFixed(1)}%';
        });
      }
    }, onError: (_) {
      // O erro efetivo é propagado pelo await abaixo.
    });

    await uploadTask;
  }

  /// Estado durável do upload em `operacoesUpload/upload_<messageId>` —
  /// permite reconciliar anexo que chegou ao Storage sem a mensagem (órfão).
  /// Best-effort: as regras novas podem ainda não estar publicadas.
  Future<void> _registrarEstadoUpload(
      String messageId, Map<String, dynamic> dados) async {
    try {
      await FirebaseFirestore.instance
          .collection('operacoesUpload')
          .doc('upload_$messageId')
          .set(dados, SetOptions(merge: true));
    } catch (e) {
      debugPrint('operacoesUpload indisponível (segue o envio): $e');
    }
  }

  Future<void> _sendMessage(String text) async {
    if ((text.trim().isEmpty && _selectedFile == null) || _isUploading) return;

    try {
      setState(() {
        _isUploading = _selectedFile != null;
        _uploadProgress = 'Preparando envio...';
      });

      final firestore = FirebaseFirestore.instance;

      // ID único criado no cliente e usado no doc global, na subcoleção e no
      // caminho do anexo — repetível e sem órfão de ID.
      final String messageId = firestore.collection('mensagens').doc().id;

      // Vínculos reais da O.S. (contrato do Prompt 1): clienteUid/clienteId
      // saem do documento da O.S., nunca de nome/placeholder.
      String osClienteUid = '';
      String osClienteId = '';
      try {
        final osDoc = await firestore
            .collection('ordensServico')
            .doc(widget.osId)
            .get();
        final osData = osDoc.data() ?? {};
        osClienteUid = (osData['clienteUid'] ?? '').toString();
        osClienteId = (osData['clienteId'] ?? '').toString();
      } catch (e) {
        debugPrint('Não foi possível ler vínculos da O.S.: $e');
      }

      String? fileURL;
      String? fileName;
      String? fileType;
      String messageType = 'text';

      if (_selectedFile != null) {
        fileName = _selectedFile!.name;
        fileType = _getFileType(fileName);
        messageType = 'file';

        await _registrarEstadoUpload(messageId, {
          'clienteUid': _currentUserId,
          'osId': widget.osId,
          'messageId': messageId,
          'arquivo': fileName,
          'estado': 'enviando',
          'criadoEm': FieldValue.serverTimestamp(),
        });

        final ref = await _uploadAnexo(
          messageId: messageId,
          fileName: fileName,
          osClienteUid: osClienteUid,
        );

        if (mounted) {
          setState(() {
            _uploadProgress = 'Upload concluído!';
          });
        }
        fileURL = await ref.getDownloadURL();

        await _registrarEstadoUpload(messageId, {
          'estado': 'arquivo_enviado',
          'path': ref.fullPath,
        });
      }

      final Map<String, dynamic> messageData = {
        "text": text.trim(),
        "senderId": _currentUserId,
        "senderName": _currentUserName,
        "senderType": _currentUserType,
        "type": messageType,
        "timestamp": Timestamp.now(),
        "lida": true, // Mensagens enviadas pelo próprio usuário já são lidas
        "osId": widget.osId,
        if (osClienteUid.isNotEmpty) "clienteUid": osClienteUid,
        if (osClienteId.isNotEmpty) "clienteId": osClienteId,
      };

      if (fileURL != null) {
        messageData["fileURL"] = fileURL;
        messageData["fileName"] = fileName;
        messageData["fileType"] = fileType;
      }

      // Doc global + subcoleção da O.S. + metadados da O.S. num ÚNICO batch:
      // ou grava tudo, ou nada (sem mensagem órfã de um lado só).
      final batch = firestore.batch();

      batch.set(firestore.collection('mensagens').doc(messageId), {
        ...messageData,
        "clienteNome": widget.clienteNome,
        "fazendaNome": widget.nomeFazenda,
        "createdAt": FieldValue.serverTimestamp(),
      });

      batch.set(
        firestore
            .collection('ordensServico')
            .doc(widget.osId)
            .collection('mensagens')
            .doc(messageId),
        {
          ...messageData,
          "globalMsgId": messageId,
        },
      );

      batch.update(firestore.collection('ordensServico').doc(widget.osId), {
        "ultimaMensagemTexto": messageType == 'file'
            ? "[Arquivo] ${fileName ?? 'Anexo'}"
            : text.trim(),
        "ultimaMensagemTimestamp": messageData["timestamp"],
      });

      await batch.commit();

      if (_selectedFile != null) {
        await _registrarEstadoUpload(messageId, {
          'estado': 'concluido',
          'concluidoEm': FieldValue.serverTimestamp(),
        });
      }

      // Limpa inputs
      _textController.clear();
      if (mounted) {
        setState(() {
          _selectedFile = null;
          _isUploading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isUploading = false;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao enviar mensagem: $e')),
        );
      }
      debugPrint("Erro ao enviar mensagem: $e");
    }
  }

  String _getFileType(String fileName) {
    final extension = fileName.split('.').last.toLowerCase();

    if (['jpg', 'jpeg', 'png', 'gif', 'webp'].contains(extension)) {
      return 'image';
    } else if (['pdf'].contains(extension)) {
      return 'pdf';
    } else if (['doc', 'docx'].contains(extension)) {
      return 'document';
    } else if (['xls', 'xlsx'].contains(extension)) {
      return 'spreadsheet';
    } else if (['mp4', 'mov', 'avi'].contains(extension)) {
      return 'video';
    } else {
      return 'file';
    }
  }

  Future<void> _pickFile() async {
    try {
      final result = await showModalBottomSheet<String>(
        context: context,
        builder: (BuildContext context) {
          return SafeArea(
            child: Wrap(
              children: <Widget>[
                ListTile(
                  leading: const Icon(Icons.photo_library),
                  title: const Text('Galeria de Fotos'),
                  onTap: () => Navigator.pop(context, 'gallery'),
                ),
                ListTile(
                  leading: const Icon(Icons.photo_camera),
                  title: const Text('Câmera'),
                  onTap: () => Navigator.pop(context, 'camera'),
                ),
                ListTile(
                  leading: const Icon(Icons.attach_file),
                  title: const Text('Documento'),
                  onTap: () => Navigator.pop(context, 'document'),
                ),
              ],
            ),
          );
        },
      );

      if (result == null) return;

      FilePickerResult? pickerResult;

      // Usar FilePicker para todos os tipos de arquivo
      if (result == 'gallery') {
        pickerResult = await FilePicker.platform.pickFiles(
          type: FileType.image,
          withData: kIsWeb, // Importante para Web: carrega os bytes
        );
      } else if (result == 'camera') {
        // Não podemos usar câmera diretamente no Web
        if (kIsWeb) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text(
                    'Função de câmera não disponível no navegador. Por favor, use a galeria.')),
          );
          return;
        } else {
          // Em dispositivos móveis, usamos FilePicker para imagens
          pickerResult = await FilePicker.platform.pickFiles(
            type: FileType.image,
            withData: kIsWeb,
          );
        }
      } else if (result == 'document') {
        pickerResult = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['pdf', 'doc', 'docx', 'xls', 'xlsx', 'txt'],
          withData: kIsWeb, // Importante para Web: carrega os bytes
        );
      }

      if (pickerResult != null && pickerResult.files.isNotEmpty) {
        setState(() {
          _selectedFile = pickerResult!.files.first;
        });
      }
    } catch (e) {
      debugPrint("Erro ao selecionar arquivo: $e");
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erro ao selecionar arquivo: $e')),
      );
    }
  }

  Future<void> _openFile(String url, String fileName) async {
    try {
      // Corrige a URL do Storage
      String urlCorrigida = _corrigirUrlStorage(url);
      
      // Se for PDF, abre no visualizador interno
      if (fileName.toLowerCase().endsWith('.pdf')) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => PDFViewerScreen(
              pdfUrl: urlCorrigida,
              pdfTitle: fileName,
              isFromFirebase: true,
            ),
          ),
        );
        return;
      }
      
      // Para outros arquivos, abre externamente
      final Uri uri = Uri.parse(urlCorrigida);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível abrir o arquivo $fileName')),
        );
      }
    } catch (e) {
      debugPrint("Erro ao abrir arquivo: $e");
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erro ao abrir arquivo: $e')),
      );
    }
  }

  Future<void> _downloadFile(String url, String fileName) async {
    // Corrige a URL do Storage antes de baixar
    String urlCorrigida = _corrigirUrlStorage(url);

    if (urlCorrigida.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('URL do arquivo inválida para download.')));
      }
      return;
    }

    if (mounted) {
      setState(() {
        _isDownloading = true;
        _downloadingFile = fileName;
      });
    }

    try {
      // Obter diretório de downloads
      Directory? dir;
      
      if (Platform.isAndroid) {
        // Primeiro tenta acessar a pasta Downloads pública
        final downloadsDir = Directory('/storage/emulated/0/Download');
        if (await downloadsDir.exists()) {
          dir = downloadsDir;
        } else {
          // Se não conseguir, usa o diretório externo do app
          dir = await getExternalStorageDirectory();
          if (dir != null) {
            // Navega até a pasta Downloads do dispositivo
            String newPath = "";
            List<String> paths = dir.path.split("/");
            for (int x = 1; x < paths.length; x++) {
              String folder = paths[x];
              if (folder != "Android") {
                newPath += "/" + folder;
              } else {
                break;
              }
            }
            newPath = newPath + "/Download";
            dir = Directory(newPath);
            
            // Cria a pasta se não existir
            if (!await dir.exists()) {
              await dir.create(recursive: true);
            }
          }
        }
      } else if (Platform.isIOS) {
        dir = await getApplicationDocumentsDirectory();
      }

      if (dir == null) {
        throw Exception('Não foi possível obter o diretório de download');
      }

      // Nome do arquivo limpo para evitar problemas
      String nomeArquivoLimpo = fileName.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
      String savePath = "${dir.path}/$nomeArquivoLimpo";
      
      developer.log('Baixando para: $savePath',
          name: 'OsChatScreen._downloadFile');

      // Baixar o arquivo
      await _dio.download(
        urlCorrigida,
        savePath,
        onReceiveProgress: (received, total) {
          if (total != -1) {
            developer.log(
                "Progresso: ${(received / total * 100).toStringAsFixed(0)}%",
                name: 'OsChatScreen._downloadFile');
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

      // Verificar se o arquivo foi salvo
      final file = File(savePath);
      if (await file.exists()) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Download concluído! Salvo em: ${dir.path}'),
              backgroundColor: Colors.green,
              action: SnackBarAction(
                label: 'ABRIR',
                textColor: Colors.white,
                onPressed: () async {
                  final result = await OpenFilex.open(savePath);
                  if (result.type != ResultType.done) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Erro ao abrir arquivo: ${result.message}'),
                          backgroundColor: Colors.red,
                        ),
                      );
                    }
                  }
                },
              ),
              duration: const Duration(seconds: 5),
            ),
          );
        }
      } else {
        throw Exception('Arquivo não foi salvo corretamente');
      }
      
    } catch (e) {
      developer.log('Erro durante o download: $e',
          name: 'OsChatScreen._downloadFile');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erro no download: ${e.toString()}'),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 5),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isDownloading = false;
          _downloadingFile = '';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      // CORREÇÃO 1: Habilita o redimensionamento quando o teclado aparece
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 1.0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: Colors.black54),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(widget.osTitle,
            style: const TextStyle(
                color: Colors.black87,
                fontWeight: FontWeight.w600,
                fontSize: 18)),
        centerTitle: true,
      ),
      // CORREÇÃO 2: Envolve o conteúdo em SafeArea para evitar sobreposição
      body: SafeArea(
        // CORREÇÃO 3: Mantém o padding inferior para evitar sobreposição com botões do sistema
        bottom: false,
        child: Column(
          children: <Widget>[
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection("ordensServico")
                    .doc(widget.osId)
                    .collection("mensagens")
                    .orderBy("timestamp", descending: false)
                    .snapshots(),
                builder: (BuildContext context,
                    AsyncSnapshot<QuerySnapshot> snapshot) {
                  if (snapshot.hasError) {
                    return Center(child: Text("Erro: ${snapshot.error}"));
                  }
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.data == null || snapshot.data!.docs.isEmpty) {
                    return const Center(
                        child:
                            Text("Nenhuma mensagem ainda. Seja o primeiro!"));
                  }

                  WidgetsBinding.instance
                      .addPostFrameCallback((_) => _scrollToBottom());

                  return ListView(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(10.0),
                    // CORREÇÃO 4: Adiciona padding inferior para garantir que a última mensagem não fique escondida
                    physics: const AlwaysScrollableScrollPhysics(),
                    children:
                        snapshot.data!.docs.map((DocumentSnapshot document) {
                      ChatMessage message = ChatMessage.fromFirestore(document);
                      return _buildMessageBubble(message);
                    }).toList(),
                  );
                },
              ),
            ),
            if (_isUploading)
              Container(
                padding:
                    const EdgeInsets.symmetric(vertical: 8.0, horizontal: 16.0),
                color: Colors.amber[100],
                child: Row(
                  children: [
                    const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.amber),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _uploadProgress,
                        style: const TextStyle(fontSize: 14),
                        maxLines: 1,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 20),
                      onPressed: () {
                        setState(() {
                          _selectedFile = null;
                          _isUploading = false;
                        });
                      },
                    ),
                  ],
                ),
              ),
            if (_isDownloading)
              Container(
                padding:
                    const EdgeInsets.symmetric(vertical: 8.0, horizontal: 16.0),
                color: Colors.blue[100],
                child: Row(
                  children: [
                    const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.blue),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Baixando $_downloadingFile...',
                        style: const TextStyle(fontSize: 14),
                        maxLines: 1,
                      ),
                    ),
                  ],
                ),
              ),
            if (_selectedFile != null && !_isUploading)
              Container(
                padding:
                    const EdgeInsets.symmetric(vertical: 8.0, horizontal: 16.0),
                color: Colors.blue[50],
                child: Row(
                  children: [
                    Icon(
                      _getFileIcon(_selectedFile!.name),
                      color: Colors.blue[700],
                      size: 20,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Arquivo: ${_selectedFile!.name.length > 20 ? _selectedFile!.name.substring(0, 20) + "..." : _selectedFile!.name}',
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.blue[700],
                        ),
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 20),
                      onPressed: () {
                        setState(() {
                          _selectedFile = null;
                        });
                      },
                    ),
                  ],
                ),
              ),
            // CORREÇÃO 5: Container de input com SafeArea próprio
            SafeArea(
              top: false,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  boxShadow: [
                    BoxShadow(
                      offset: const Offset(0, -2),
                      blurRadius: 4,
                      color: Colors.black.withOpacity(0.1),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 8.0, vertical: 4.0),
                  child: Row(
                    children: <Widget>[
                      IconButton(
                        icon: const Icon(Icons.attach_file),
                        onPressed: _pickFile,
                        color: Colors.grey[700],
                      ),
                      Expanded(
                        child: TextField(
                          controller: _textController,
                          focusNode:
                              _focusNode, // CORREÇÃO 6: Adiciona FocusNode
                          decoration: InputDecoration(
                            hintText: _selectedFile != null
                                ? "Adicione um comentário ao arquivo..."
                                : "Digite uma mensagem...",
                            border: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16.0, vertical: 8.0),
                          ),
                          textCapitalization: TextCapitalization.sentences,
                          keyboardType: TextInputType.multiline,
                          maxLines: 5,
                          minLines: 1,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.send),
                        onPressed: _textController.text.trim().isNotEmpty ||
                                _selectedFile != null
                            ? () => _sendMessage(_textController.text)
                            : null,
                        color: _textController.text.trim().isNotEmpty ||
                                _selectedFile != null
                            ? Colors.green
                            : Colors.grey,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _getFileIcon(String fileName) {
    final fileType = _getFileType(fileName);

    switch (fileType) {
      case 'image':
        return Icons.image;
      case 'pdf':
        return Icons.picture_as_pdf;
      case 'document':
        return Icons.description;
      case 'spreadsheet':
        return Icons.table_chart;
      case 'video':
        return Icons.video_file;
      default:
        return Icons.insert_drive_file;
    }
  }

  Widget _buildMessageBubble(ChatMessage message) {
    final bool isMe = message.senderId == _currentUserId;
    final bool isFile = message.type == 'file';
    final bool isImage = isFile && message.fileType == 'image';

    final time = DateFormat('HH:mm').format(message.timestamp.toDate());

    // Determina a cor do nome do remetente
    final Color nameColor = isMe ? Colors.green[700]! : Colors.blue[700]!;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        mainAxisAlignment:
            isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isMe) ...[
            CircleAvatar(
              radius: 16,
              backgroundColor: Color.fromARGB(
                  204, nameColor.red, nameColor.green, nameColor.blue),
              child: Text(
                message.senderName.isNotEmpty
                    ? message.senderName[0].toUpperCase()
                    : "?",
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Container(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.75,
              ),
              decoration: BoxDecoration(
                color: isMe ? Colors.green[100] : Colors.white,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.05),
                    blurRadius: 2,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!isMe)
                    Padding(
                      padding: const EdgeInsets.only(
                          left: 12.0, right: 12.0, top: 8.0, bottom: 0),
                      child: Text(
                        // Limitar o nome para evitar problemas de ellipsis
                        message.senderName.length > 20
                            ? message.senderName.substring(0, 20)
                            : message.senderName,
                        style: TextStyle(
                          color: nameColor,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                        maxLines: 1,
                      ),
                    ),
                  if (isImage && message.fileUrl != null)
                    GestureDetector(
                      onTap: () => _openFile(
                          message.fileUrl!, message.fileName ?? 'imagem.jpg'),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8.0),
                        child: Image.network(
                          _corrigirUrlStorage(message.fileUrl!),
                          fit: BoxFit.cover,
                          width: double.infinity,
                          height: 200,
                          loadingBuilder: (context, child, loadingProgress) {
                            if (loadingProgress == null) return child;
                            return SizedBox(
                              height: 200,
                              child: Center(
                                child: CircularProgressIndicator(
                                  value: loadingProgress.expectedTotalBytes !=
                                          null
                                      ? loadingProgress.cumulativeBytesLoaded /
                                          loadingProgress.expectedTotalBytes!
                                      : null,
                                ),
                              ),
                            );
                          },
                          errorBuilder: (context, error, stackTrace) {
                            return Container(
                              height: 100,
                              color: Colors.grey[300],
                              child: const Center(
                                child: Icon(Icons.error, color: Colors.red),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  if (isFile && !isImage && message.fileUrl != null)
                    Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.grey[200],
                          borderRadius: BorderRadius.circular(8.0),
                        ),
                        padding: const EdgeInsets.all(12.0),
                        child: Row(
                          children: [
                            Icon(
                              _getFileIcon(message.fileName ?? ''),
                              color: Colors.blue[700],
                              size: 36,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Usando interpolação de string
                                  Text(
                                    message.fileName != null &&
                                            message.fileName!.length > 20
                                        ? '${message.fileName!.substring(0, 20)}...'
                                        : message.fileName ?? 'Arquivo',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      // Botão Visualizar
                                      Expanded(
                                        child: ElevatedButton.icon(
                                          icon: const Icon(Icons.visibility, size: 16),
                                          label: const Text('Ver', style: TextStyle(fontSize: 12)),
                                          style: ElevatedButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                            backgroundColor: Colors.blue[700],
                                            foregroundColor: Colors.white,
                                            minimumSize: const Size(0, 30),
                                          ),
                                          onPressed: () => _openFile(
                                              message.fileUrl!, 
                                              message.fileName ?? 'arquivo'
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      // Botão Baixar
                                      Expanded(
                                        child: ElevatedButton.icon(
                                          icon: const Icon(Icons.download, size: 16),
                                          label: const Text('Baixar', style: TextStyle(fontSize: 12)),
                                          style: ElevatedButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                            backgroundColor: Colors.green[700],
                                            foregroundColor: Colors.white,
                                            minimumSize: const Size(0, 30),
                                          ),
                                          onPressed: _isDownloading 
                                              ? null 
                                              : () => _downloadFile(
                                                  message.fileUrl!, 
                                                  message.fileName ?? 'arquivo'
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (message.text.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.all(12.0),
                      child: Text(
                        message.text,
                        style: const TextStyle(fontSize: 16),
                        maxLines: 20,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(
                        left: 12.0, right: 12.0, bottom: 8.0, top: 0),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          time,
                          style: TextStyle(
                            color: Colors.grey[600],
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (isMe) const SizedBox(width: 8),
        ],
      ),
    );
  }
}