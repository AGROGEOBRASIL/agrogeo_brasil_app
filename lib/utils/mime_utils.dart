// lib/utils/mime_utils.dart
//
// MIME real por extensão para uploads do app. O contrato do Storage
// (Prompt 1) exige contentType verdadeiro; `application/octet-stream` só é
// aceito para um conjunto controlado de extensões (.pdf/.kml e mídias) — o
// caminho real do WhatsApp, que entrega PDF/KML como octet-stream.
//
// Pura/testável em VM (test/chat_canais_test.dart).

const Map<String, String> mimePorExtensao = {
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'heic': 'image/heic',
  'bmp': 'image/bmp',
  'pdf': 'application/pdf',
  'kml': 'application/vnd.google-earth.kml+xml',
  'mp4': 'video/mp4',
  'mov': 'video/quicktime',
  '3gp': 'video/3gpp',
  'avi': 'video/x-msvideo',
  'mp3': 'audio/mpeg',
  'm4a': 'audio/mp4',
  'ogg': 'audio/ogg',
  'opus': 'audio/opus',
  'wav': 'audio/wav',
  'txt': 'text/plain',
  // Office: o picker do chat oferece essas extensões; as rules do Storage
  // aceitam tanto o MIME real quanto octet-stream com a extensão.
  'doc': 'application/msword',
  'docx':
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xls': 'application/vnd.ms-excel',
  'xlsx':
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
};

/// MIME para o nome de arquivo; desconhecido cai em octet-stream (as regras
/// do Storage decidem pela extensão nesse caso).
String mimeParaArquivo(String fileName) {
  final ext = fileName.split('.').last.toLowerCase();
  return mimePorExtensao[ext] ?? 'application/octet-stream';
}
