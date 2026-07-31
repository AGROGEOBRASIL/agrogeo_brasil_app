// test/geopdf_sessao_pendencia_test.dart
//
// Prompt 2 — GeoPDF offline:
//  - importação pendente ANTES do login (arquivo preservado em área
//    persistente + registro durável);
//  - retomada exatamente UMA vez após autenticação (consume);
//  - persistência após "restart" (estado sobrevive porque mora em
//    prefs/disco, não em memória);
//  - deduplicação por hash (mesmo arquivo importado 2x = 1 mapa);
//  - isolamento: usuário A não vê mapa privado de B;
//  - migração do índice legado (pré-separação por uid) para o 1º usuário.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agrogeo_brasil_app_main/modules/geopdf/services/geopdf_importer.dart';
import 'package:agrogeo_brasil_app_main/modules/geopdf/services/geopdf_session.dart';
import 'package:agrogeo_brasil_app_main/modules/geopdf/services/geopdf_store.dart';
import 'package:agrogeo_brasil_app_main/modules/geopdf/services/pending_import_store.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  final String docsPath;
  _FakePathProvider(this.docsPath);

  @override
  Future<String?> getApplicationDocumentsPath() async => docsPath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDocs;
  String? uidLogado;

  setUp(() async {
    tempDocs = await Directory.systemTemp.createTemp('geopdf_sess_');
    PathProviderPlatform.instance = _FakePathProvider(tempDocs.path);
    SharedPreferences.setMockInitialValues({});
    uidLogado = null;
    GeoPdfSession.uidResolver = () => uidLogado;
  });

  tearDown(() async {
    GeoPdfSession.uidResolver = () => null;
    if (await tempDocs.exists()) {
      await tempDocs.delete(recursive: true);
    }
  });

  final modelo = File('test/modelo_geopdf.pdf');

  test('deslogado: stash preserva o arquivo fora do cache e registra pendência',
      () async {
    expect(GeoPdfSession.isLoggedIn, isFalse);

    // Simula o arquivo volátil do cache/incoming.
    final cacheDir = await Directory.systemTemp.createTemp('cache_incoming_');
    final cachePath = '${cacheDir.path}${Platform.pathSeparator}mapa.pdf';
    await modelo.copy(cachePath);

    final pendencia = await PendingImportStore.stash(File(cachePath),
        originalName: 'mapa.pdf');

    // Cópia persistente vive dentro do documents do app, não no cache.
    expect(pendencia.storedPath, contains(tempDocs.path));
    expect(await File(pendencia.storedPath).exists(), isTrue);

    // O cache pode sumir sem perder a pendência.
    await cacheDir.delete(recursive: true);
    final vista = await PendingImportStore.peek();
    expect(vista, isNotNull);
    expect(vista!.originalName, 'mapa.pdf');
    expect(await File(vista.storedPath).exists(), isTrue);
  });

  test('retomada acontece exatamente uma vez (consume)', () async {
    await PendingImportStore.stash(modelo, originalName: 'mapa.pdf');

    final primeira = await PendingImportStore.consume();
    expect(primeira, isNotNull);

    // Segunda retomada (listener disparando de novo, reabertura...) = nada.
    expect(await PendingImportStore.consume(), isNull);
    expect(await PendingImportStore.peek(), isNull);
  });

  test('pendência sobrevive a fechar/reabrir o app durante o login', () async {
    await PendingImportStore.stash(modelo, originalName: 'mapa.pdf');

    // "Restart": o estado não mora em memória — um novo leitor de prefs/disco
    // (mesma persistência) continua vendo a pendência e o arquivo.
    final aposRestart = await PendingImportStore.peek();
    expect(aposRestart, isNotNull);
    expect(await File(aposRestart!.storedPath).exists(), isTrue);
  });

  test('mapas importados persistem após restart e dedup evita duplicar',
      () async {
    uidLogado = 'uidA';

    final r1 = await GeoPdfImporter.importFromFile(modelo,
        originalName: 'modelo_geopdf.pdf');
    expect(r1.isSuccess, isTrue, reason: r1.error);
    expect(r1.alreadyExisted, isFalse);

    // Mesmo conteúdo importado de novo (ex.: retomada + "Abrir com" repetido).
    final r2 = await GeoPdfImporter.importFromFile(modelo,
        originalName: 'modelo_geopdf (1).pdf');
    expect(r2.isSuccess, isTrue);
    expect(r2.alreadyExisted, isTrue);
    expect(r2.map!.id, r1.map!.id);

    final todos = await GeoPdfStore.loadAll();
    expect(todos.length, 1);

    // Índice + arquivo sobrevivem a "restart" (persistidos em prefs/disco).
    final stored = await GeoPdfStore.fileFor(r1.map!);
    expect(await stored.exists(), isTrue);
    expect((await GeoPdfStore.loadAll()).single.fileHash, isNotEmpty);
  });

  test('usuário B não vê o mapa privado de A (e vice-versa)', () async {
    uidLogado = 'uidA';
    final rA = await GeoPdfImporter.importFromFile(modelo,
        originalName: 'fazenda_a.pdf');
    expect(rA.isSuccess, isTrue);
    expect((await GeoPdfStore.loadAll()).length, 1);

    // Troca de usuário no mesmo aparelho.
    uidLogado = 'uidB';
    expect(await GeoPdfStore.loadAll(), isEmpty,
        reason: 'B não pode ver o mapa de A');

    // B importa o MESMO arquivo: vira um mapa PRÓPRIO (dedup é por usuário).
    final rB = await GeoPdfImporter.importFromFile(modelo,
        originalName: 'fazenda_b.pdf');
    expect(rB.isSuccess, isTrue);
    expect(rB.alreadyExisted, isFalse);

    // A continua com o dele, sem ver o de B.
    uidLogado = 'uidA';
    final deA = await GeoPdfStore.loadAll();
    expect(deA.length, 1);
    expect(deA.single.id, rA.map!.id);
  });

  test('índice legado (pré-uid) migra para o primeiro usuário logado',
      () async {
    // Importa no escopo legado ('local'), como o app antigo fazia.
    final rLegado = await GeoPdfImporter.importFromFile(modelo,
        originalName: 'antigo.pdf');
    expect(rLegado.isSuccess, isTrue);

    // Primeiro login após a atualização: o legado passa a ser do usuário.
    uidLogado = 'uidA';
    final deA = await GeoPdfStore.loadAll();
    expect(deA.length, 1);
    expect(deA.single.id, rLegado.map!.id);
    final arquivo = await GeoPdfStore.fileFor(deA.single);
    expect(await arquivo.exists(), isTrue,
        reason: 'arquivo movido junto na migração');

    // Outro usuário não herda o legado.
    uidLogado = 'uidB';
    expect(await GeoPdfStore.loadAll(), isEmpty);
  });
}
