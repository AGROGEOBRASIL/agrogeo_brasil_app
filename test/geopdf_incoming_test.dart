// test/geopdf_incoming_test.dart
//
// Testes da lógica PURA do recebimento de arquivos do sistema ("Abrir com"):
//  - classificação por extensão (incomingFileKind);
//  - centroide dentro/fora do extent (MeasurementImporter.isOutsideExtent);
//  - mensagem-resumo da importação (summaryMessage).
//
// O parse de KML e a persistência (path_provider) são testados/usados em
// device; aqui ficam só as partes determinísticas.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:agrogeo_brasil_app_main/modules/geopdf/models/geopdf_map.dart';
import 'package:agrogeo_brasil_app_main/modules/geopdf/services/incoming_file_router.dart';
import 'package:agrogeo_brasil_app_main/modules/geopdf/services/measurement_importer.dart';

GeoPdfMap _mapWithExtent() => const GeoPdfMap(
      id: '1',
      title: 'Fazenda',
      fileName: 'f.pdf',
      sizeBytes: 1,
      importedAtMillis: 0,
      isGeoreferenced: true,
      epsg: 4326,
      minLat: -9.2,
      maxLat: -9.0,
      minLon: -55.3,
      maxLon: -55.1,
    );

void main() {
  group('incomingFileKind', () {
    test('reconhece pdf e kml (case-insensitive)', () {
      expect(incomingFileKind('/tmp/a.pdf'), IncomingFileKind.pdf);
      expect(incomingFileKind('/tmp/A.PDF'), IncomingFileKind.pdf);
      expect(incomingFileKind('/data/incoming/talhao.kml'), IncomingFileKind.kml);
      expect(incomingFileKind('X.KmL'), IncomingFileKind.kml);
    });

    test('desconhecido para outras extensões', () {
      expect(incomingFileKind('/tmp/a.kmz'), IncomingFileKind.unknown);
      expect(incomingFileKind('/tmp/a.txt'), IncomingFileKind.unknown);
      expect(incomingFileKind('semextensao'), IncomingFileKind.unknown);
    });
  });

  group('sniffFileKind (fallback por conteúdo)', () {
    test('assinatura %PDF -> pdf', () {
      final bytes = utf8.encode('%PDF-1.7\n%âãÏÓ\n1 0 obj');
      expect(sniffFileKind(bytes), IncomingFileKind.pdf);
    });

    test('XML com <kml e namespace -> kml', () {
      const kml = '<?xml version="1.0" encoding="UTF-8"?>\n'
          '<kml xmlns="http://www.opengis.net/kml/2.2"><Document/></kml>';
      expect(sniffFileKind(utf8.encode(kml)), IncomingFileKind.kml);
    });

    test('KML com BOM UTF-8 antes da declaração -> kml', () {
      const kml = '<?xml version="1.0"?><kml><Document/></kml>';
      final withBom = <int>[0xEF, 0xBB, 0xBF, ...utf8.encode(kml)];
      expect(sniffFileKind(withBom), IncomingFileKind.kml);
    });

    test('<kml> sem atributos (case-insensitive) -> kml', () {
      expect(sniffFileKind(utf8.encode('  <KML>\n<Document/>\n</KML>')),
          IncomingFileKind.kml);
    });

    test('binário aleatório -> unknown', () {
      final bytes = <int>[0x00, 0x01, 0x02, 0xFF, 0xAB, 0x10, 0x42, 0x99];
      expect(sniffFileKind(bytes), IncomingFileKind.unknown);
    });

    test('vazio -> unknown', () {
      expect(sniffFileKind(const []), IncomingFileKind.unknown);
    });

    test('texto comum sem <kml -> unknown', () {
      expect(sniffFileKind(utf8.encode('apenas um texto qualquer')),
          IncomingFileKind.unknown);
    });
  });

  group('MeasurementImporter.isOutsideExtent', () {
    final map = _mapWithExtent();

    test('polígono dentro do extent', () {
      final verts = <List<double>>[
        [-9.10, -55.20],
        [-9.10, -55.19],
        [-9.09, -55.19],
      ];
      expect(MeasurementImporter.isOutsideExtent(map, verts), isFalse);
    });

    test('polígono com centroide fora do extent', () {
      final verts = <List<double>>[
        [-8.50, -54.00],
        [-8.50, -53.99],
        [-8.49, -53.99],
      ];
      expect(MeasurementImporter.isOutsideExtent(map, verts), isTrue);
    });

    test('mapa sem extent nunca é "fora"', () {
      const noExtent = GeoPdfMap(
        id: '2',
        title: 'X',
        fileName: 'x.pdf',
        sizeBytes: 1,
        importedAtMillis: 0,
        isGeoreferenced: false,
      );
      expect(
          MeasurementImporter.isOutsideExtent(noExtent, [
            [-9.1, -55.2]
          ]),
          isFalse);
    });
  });

  group('MeasurementImporter.summaryMessage', () {
    KmlImportOutcome out(int imported, int outside) =>
        KmlImportOutcome(saved: const [], imported: imported, outside: outside);

    test('nenhum polígono', () {
      expect(MeasurementImporter.summaryMessage(out(0, 0)),
          'Nenhum polígono encontrado neste KML.');
    });

    test('singular e plural', () {
      expect(MeasurementImporter.summaryMessage(out(1, 0)),
          '1 medição importada.');
      expect(MeasurementImporter.summaryMessage(out(3, 0)),
          '3 medições importadas.');
    });

    test('inclui contagem de fora do mapa', () {
      expect(MeasurementImporter.summaryMessage(out(2, 1)),
          '2 medições importadas. 1 está fora deste mapa.');
      expect(MeasurementImporter.summaryMessage(out(4, 2)),
          '4 medições importadas. 2 estão fora deste mapa.');
    });
  });
}
