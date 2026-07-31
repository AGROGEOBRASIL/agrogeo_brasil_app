// lib/modules/geopdf/models/geopdf_map.dart
//
// Metadados de um GeoPDF importado pelo usuário e guardado localmente.
//
// IMPORTANTE: guardamos apenas o NOME do arquivo (não o caminho absoluto). No
// iOS o diretório do container do app pode mudar entre execuções/atualizações,
// então o caminho completo é resolvido em runtime a partir de
// getApplicationDocumentsDirectory()/geopdf (ver GeoPdfStore.fileFor).

class GeoPdfMap {
  /// Identificador único (timestamp de importação).
  final String id;

  /// Nome de exibição (default: nome do arquivo sem extensão).
  final String title;

  /// Nome do arquivo armazenado dentro do diretório `geopdf/` do app.
  final String fileName;

  /// Tamanho do arquivo em bytes.
  final int sizeBytes;

  /// Momento da importação (millis desde epoch).
  final int importedAtMillis;

  /// Se o georreferenciamento ISO32000 foi lido com sucesso.
  final bool isGeoreferenced;

  /// Motivo pelo qual o georreferenciamento não foi aceito (CRS não
  /// suportado, GPTS ausente/insuficiente, erro do parser...). Null quando
  /// [isGeoreferenced] é true.
  final String? georefError;

  /// EPSG do GCS, quando georreferenciado.
  final int? epsg;

  /// Extensão geográfica (graus) a partir dos GPTS, quando disponível.
  final double? minLat;
  final double? maxLat;
  final double? minLon;
  final double? maxLon;

  /// SHA-256 do conteúdo do PDF — deduplica importações do mesmo arquivo
  /// (ex.: retomada pós-login, "Abrir com" repetido). Null em mapas antigos.
  final String? fileHash;

  const GeoPdfMap({
    required this.id,
    required this.title,
    required this.fileName,
    required this.sizeBytes,
    required this.importedAtMillis,
    required this.isGeoreferenced,
    this.georefError,
    this.epsg,
    this.minLat,
    this.maxLat,
    this.minLon,
    this.maxLon,
    this.fileHash,
  });

  DateTime get importedAt =>
      DateTime.fromMillisecondsSinceEpoch(importedAtMillis);

  bool get hasExtent =>
      minLat != null && maxLat != null && minLon != null && maxLon != null;

  GeoPdfMap copyWith({String? title}) => GeoPdfMap(
        id: id,
        title: title ?? this.title,
        fileName: fileName,
        sizeBytes: sizeBytes,
        importedAtMillis: importedAtMillis,
        isGeoreferenced: isGeoreferenced,
        georefError: georefError,
        epsg: epsg,
        minLat: minLat,
        maxLat: maxLat,
        minLon: minLon,
        maxLon: maxLon,
        fileHash: fileHash,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'fileName': fileName,
        'sizeBytes': sizeBytes,
        'importedAtMillis': importedAtMillis,
        'isGeoreferenced': isGeoreferenced,
        'georefError': georefError,
        'epsg': epsg,
        'minLat': minLat,
        'maxLat': maxLat,
        'minLon': minLon,
        'maxLon': maxLon,
        'fileHash': fileHash,
      };

  factory GeoPdfMap.fromJson(Map<String, dynamic> json) => GeoPdfMap(
        id: json['id'] as String,
        title: json['title'] as String,
        fileName: json['fileName'] as String,
        sizeBytes: (json['sizeBytes'] as num).toInt(),
        importedAtMillis: (json['importedAtMillis'] as num).toInt(),
        isGeoreferenced: json['isGeoreferenced'] as bool? ?? false,
        georefError: json['georefError'] as String?,
        epsg: (json['epsg'] as num?)?.toInt(),
        minLat: (json['minLat'] as num?)?.toDouble(),
        maxLat: (json['maxLat'] as num?)?.toDouble(),
        minLon: (json['minLon'] as num?)?.toDouble(),
        maxLon: (json['maxLon'] as num?)?.toDouble(),
        fileHash: json['fileHash'] as String?,
      );
}
