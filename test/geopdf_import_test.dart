// test/geopdf_import_test.dart
//
// Validação da Etapa 2: importar um GeoPDF copia o arquivo, lê o resumo do
// georreferenciamento e persiste no índice local. Usa mocks de path_provider
// (diretório temporário) e shared_preferences (em memória), exercitando a
// mesma lógica usada no app.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agrogeo_brasil_app_main/modules/geopdf/models/geopdf_map.dart';
import 'package:agrogeo_brasil_app_main/modules/geopdf/services/geopdf_importer.dart';
import 'package:agrogeo_brasil_app_main/modules/geopdf/services/geopdf_store.dart';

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

  setUp(() async {
    tempDocs = await Directory.systemTemp.createTemp('geopdf_test_');
    PathProviderPlatform.instance = _FakePathProvider(tempDocs.path);
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    if (await tempDocs.exists()) {
      await tempDocs.delete(recursive: true);
    }
  });

  test('importa o modelo, lê georreferenciamento e persiste no índice', () async {
    final src = File('test/modelo_geopdf.pdf');
    expect(src.existsSync(), isTrue);

    // Índice começa vazio.
    expect(await GeoPdfStore.loadAll(), isEmpty);

    final result =
        await GeoPdfImporter.importFromFile(src, originalName: 'modelo_geopdf.pdf');

    expect(result.isSuccess, isTrue, reason: result.error);
    final map = result.map!;

    // Metadados e georreferenciamento lidos.
    expect(map.title, 'modelo_geopdf');
    expect(map.isGeoreferenced, isTrue);
    expect(map.epsg, 4326);
    expect(map.sizeBytes, src.lengthSync());
    expect(map.hasExtent, isTrue);
    expect(map.minLat, lessThan(map.maxLat!));
    expect(map.minLon, lessThan(map.maxLon!));
    // Extensão coerente com o modelo (Pará/MT, ~ -6.5..-6.37 / -55.5..-55.32).
    expect(map.minLat, closeTo(-6.5055, 0.001));
    expect(map.maxLat, closeTo(-6.3771, 0.001));
    expect(map.minLon, closeTo(-55.5036, 0.001));
    expect(map.maxLon, closeTo(-55.3218, 0.001));

    // Arquivo copiado para o diretório do app.
    final stored = await GeoPdfStore.fileFor(map);
    expect(await stored.exists(), isTrue);
    expect(await stored.length(), src.lengthSync());

    // Persistido no índice.
    final all = await GeoPdfStore.loadAll();
    expect(all.length, 1);
    expect(all.first.id, map.id);

    // Exclusão remove do índice e apaga o arquivo.
    await GeoPdfStore.remove(map);
    expect(await GeoPdfStore.loadAll(), isEmpty);
    expect(await stored.exists(), isFalse);
  });

  test('GeoPdfMap faz round-trip de JSON', () {
    const original = GeoPdfMap(
      id: '12345',
      title: 'Fazenda X',
      fileName: '12345_fazenda.pdf',
      sizeBytes: 1024,
      importedAtMillis: 12345,
      isGeoreferenced: true,
      epsg: 4326,
      minLat: -6.5,
      maxLat: -6.3,
      minLon: -55.5,
      maxLon: -55.3,
    );
    final back = GeoPdfMap.fromJson(original.toJson());
    expect(back.id, original.id);
    expect(back.title, original.title);
    expect(back.fileName, original.fileName);
    expect(back.isGeoreferenced, isTrue);
    expect(back.epsg, 4326);
    expect(back.maxLon, -55.3);
  });
}
