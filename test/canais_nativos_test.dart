// test/canais_nativos_test.dart
//
// Prompt 2 — mocks dos MethodChannels nativos:
//  - `agrogeo_brasil_app/downloads` (PdfService): contrato de métodos e
//    argumentos que a MainActivity ATIVA agora implementa (o canal estava
//    morto em produção — implementação vivia na MainActivity não carregada);
//  - `agrogeo_brasil_app/incoming_files` (IncomingFileService): cold start
//    (getInitialFile) e warm start (onFile vindo do nativo);
//  - normalização de MIME dos anexos do chat (contrato do Storage).
//
// O lado nativo real (Kotlin/Swift) só é exercitável em aparelho — aqui
// validamos o contrato Dart<->canal.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agrogeo_brasil_app_main/modules/geopdf/services/incoming_file_service.dart';
import 'package:agrogeo_brasil_app_main/screens/pdf_service.dart';
import 'package:agrogeo_brasil_app_main/utils/mime_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  group('canal agrogeo_brasil_app/downloads (PdfService)', () {
    const channel = MethodChannel('agrogeo_brasil_app/downloads');
    final chamadas = <MethodCall>[];

    setUp(() {
      chamadas.clear();
      messenger.setMockMethodCallHandler(channel, (call) async {
        chamadas.add(call);
        switch (call.method) {
          case 'getAndroidApiLevel':
            return 34;
          case 'saveToDownloads':
            return '/storage/emulated/0/Download/${call.arguments['fileName']}';
          case 'saveAndOpenPdf':
            return 'PDF salvo e aberto com sucesso';
          case 'openPdfFromDownloads':
            return 'PDF aberto com sucesso';
          default:
            throw MissingPluginException();
        }
      });
    });

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('saveToDownloads envia fileName com .pdf e os bytes', () async {
      final bytes = Uint8List.fromList([1, 2, 3]);
      final path = await PdfService.salvarPdfDownloads(bytes, 'relatorio');

      expect(path, '/storage/emulated/0/Download/relatorio.pdf');
      expect(chamadas.single.method, 'saveToDownloads');
      expect(chamadas.single.arguments['fileName'], 'relatorio.pdf');
      expect(chamadas.single.arguments['bytes'], bytes);
    });

    test('saveAndOpenPdf e openPdfFromDownloads seguem o contrato', () async {
      final ok =
          await PdfService.salvarEAbrirPdf(Uint8List.fromList([9]), 'os.pdf');
      expect(ok, isTrue);
      expect(chamadas.last.method, 'saveAndOpenPdf');

      final aberto = await PdfService.abrirPdfDownloads('os.pdf');
      expect(aberto, isTrue);
      expect(chamadas.last.method, 'openPdfFromDownloads');
      expect(chamadas.last.arguments['fileName'], 'os.pdf');
    });

    test('erro nativo não crasha: devolve null/false', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'SAVE_ERROR', message: 'sem espaço');
      });
      expect(await PdfService.salvarPdfDownloads(Uint8List(1), 'x'), isNull);
      expect(await PdfService.salvarEAbrirPdf(Uint8List(1), 'x'), isFalse);
      expect(await PdfService.abrirPdfDownloads('x'), isFalse);
    });
  });

  group('canal agrogeo_brasil_app/incoming_files (IncomingFileService)', () {
    const channel = MethodChannel('agrogeo_brasil_app/incoming_files');

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('cold start: getInitialFile devolve o caminho e tolera erro', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'getInitialFile');
        return '/cache/incoming/mapa.pdf';
      });
      expect(await IncomingFileService.getInitialFile(),
          '/cache/incoming/mapa.pdf');

      messenger.setMockMethodCallHandler(channel, (call) async {
        throw MissingPluginException(); // iOS/plataforma sem canal
      });
      expect(await IncomingFileService.getInitialFile(), isNull);
    });

    test('warm start: onFile do nativo chega no callback registrado', () async {
      final recebidos = <String>[];
      IncomingFileService.init(recebidos.add);

      // Simula o nativo invocando "onFile" no canal.
      final envelope = const StandardMethodCodec()
          .encodeMethodCall(const MethodCall('onFile', '/cache/incoming/a.kml'));
      await messenger.handlePlatformMessage(
          'agrogeo_brasil_app/incoming_files', envelope, (_) {});

      expect(recebidos, ['/cache/incoming/a.kml']);
    });
  });

  group('MIME dos anexos (contrato do Storage)', () {
    test('extensões conhecidas ganham MIME real', () {
      expect(mimeParaArquivo('doc.pdf'), 'application/pdf');
      expect(mimeParaArquivo('area.KML'), 'application/vnd.google-earth.kml+xml');
      expect(mimeParaArquivo('foto.JPG'), 'image/jpeg');
      expect(mimeParaArquivo('video.mp4'), 'video/mp4');
      expect(mimeParaArquivo('nota.txt'), 'text/plain');
    });

    test('Office ganha MIME real (picker do chat oferece essas extensões)', () {
      expect(mimeParaArquivo('contrato.doc'), 'application/msword');
      expect(
        mimeParaArquivo('contrato.DOCX'),
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      );
      expect(mimeParaArquivo('planilha.xls'), 'application/vnd.ms-excel');
      expect(
        mimeParaArquivo('planilha.xlsx'),
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
    });

    test('desconhecido cai em octet-stream (regras decidem pela extensão)', () {
      expect(mimeParaArquivo('sem_extensao'), 'application/octet-stream');
      expect(mimeParaArquivo('programa.exe'), 'application/octet-stream');
    });
  });
}
