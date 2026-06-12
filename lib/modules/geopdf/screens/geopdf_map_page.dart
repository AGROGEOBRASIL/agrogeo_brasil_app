// lib/modules/geopdf/screens/geopdf_map_page.dart
//
// Visualizador do GeoPDF: rasteriza a página (pdfx) e exibe num flutter_map
// com CRS.simple + overlay da imagem. Plota a posição GPS em tempo real sobre
// o mapa e mostra a coordenada atual em UTM SIRGAS 2000 num painel fixo.
//
// Coordenadas do mapa (CrsSimple): NÃO usamos os pixels da imagem diretamente
// como LatLng — a classe LatLng (latlong2) só aceita lat∈[-90,90] e lon∈[-180,
// 180] e, em release (asserts removidos), valores fora desse range são CLAMPADOS
// silenciosamente, fazendo a câmera nunca enquadrar o raster. Em vez disso,
// escalamos o espaço de pixels para dentro do range válido com um fator único
// `_scale` (preserva o aspect ratio) via `_pixelToMapCoord(px, py)`:
//   LatLng(lat = py * _scale, lng = px * _scale), origem (0,0) inf-esquerda.
// O GPS é plotado convertendo lat/lon -> (u,v) normalizado (afim) -> pixel
// (u*width, v*height) -> _pixelToMapCoord.
//
// Câmera travada nos bounds da imagem (CameraConstraint.contain) e zoom mínimo
// = mapa inteiro na tela: pan/zoom nunca saem do raster. Quando o GPS está fora
// do extent do mapa, NÃO auto-centraliza nem plota a bolinha no vazio — mostra
// um indicador de direção na borda e um chip "fora do mapa" com distância.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/area_measurement_record.dart';
import '../models/geopdf_map.dart';
import '../services/area_calculator.dart';
import '../services/coordinate_service.dart';
import '../services/geopdf_geo_parser.dart';
import '../services/geopdf_renderer.dart';
import '../services/geopdf_store.dart';
import '../services/kml_service.dart';
import '../services/location_service.dart';
import '../services/measurement_store.dart';
import '../widgets/crosshair.dart';
import '../widgets/measure_toolbar.dart';

class GeoPdfMapPage extends StatefulWidget {
  final GeoPdfMap map;
  const GeoPdfMapPage({super.key, required this.map});

  @override
  State<GeoPdfMapPage> createState() => _GeoPdfMapPageState();
}

class _GeoPdfMapPageState extends State<GeoPdfMapPage> {
  static const Color _green = Color(0xFF388E3C);
  // Cor das medições salvas no mapa (distinta do verde da medição em curso).
  static const Color _savedColor = Color(0xFF1565C0);
  static final NumberFormat _nf = NumberFormat('#,##0.00', 'pt_BR');
  static final NumberFormat _nfHa = NumberFormat('#,##0.0000', 'pt_BR');

  static const Map<String, String> _dirWords = {
    'N': 'ao norte',
    'S': 'ao sul',
    'L': 'a leste',
    'O': 'a oeste',
    'NL': 'a nordeste',
    'NO': 'a noroeste',
    'SL': 'a sudeste',
    'SO': 'a sudoeste',
  };

  final MapController _mapController = MapController();

  RenderedPage? _rendered;
  LatLngBounds? _bounds;
  GeoAffine? _affine;
  bool _loading = true;
  String? _error;

  // Fator que mapeia pixels da imagem -> coordenada de mapa válida.
  // height -> latitude (limite ±90) e width -> longitude (limite ±180), então a
  // latitude é o eixo mais restrito. Escalamos para caber sob 85/175 (margem) em
  // AMBOS os eixos com o MESMO fator (preserva o aspect ratio do raster).
  double _scale = 1.0;

  /// Converte um ponto em PIXELS da imagem (px=x, py=y, origem inf-esquerda)
  /// para a coordenada do mapa (CrsSimple) dentro do range válido de LatLng.
  LatLng _pixelToMapCoord(double px, double py) =>
      LatLng(py * _scale, px * _scale);

  // Zoom de enquadramento (mapa inteiro), medido quando o mapa fica pronto.
  // É o zoom-out MÁXIMO permitido (minZoom da câmera). Fica null até calibrar.
  double? _fitZoom;

  // Piso permissivo de zoom usado SÓ durante o fit. Em CrsSimple a escala é
  // 256·2^zoom, então enquadrar um raster grande exige zoom NEGATIVO (~-5). O
  // CameraFit.bounds, porém, tem minZoom padrão = 0 e clampa o fit em 0 (mapa
  // fica 256× ampliado, sem zoom-out). Damos à câmera/fit um piso bem abaixo
  // disso para o fit calcular o zoom real; depois travamos minZoom = _fitZoom.
  static const double _permissiveMinZoom = -20.0;

  // Quanto de zoom-IN além do enquadramento (octaves). +6 = até 64× o fit,
  // suficiente para escala de campo num raster de 3000px.
  static const double _zoomInRange = 6.0;

  // GPS
  StreamSubscription<Position>? _posSub;
  GpsStatus? _gpsStatus;
  Position? _position;
  UtmCoordinate? _utm;
  List<double>? _uv; // (u,v) normalizado da posição atual
  bool _follow = true; // centraliza no GPS (só quando dentro do mapa)

  // --- Medição de área (estilo Avenza) ------------------------------------
  // Modo de medição: mira fixa no centro + barra de ferramentas. Toggle.
  bool _measureMode = false;
  // Vértices do polígono em lat/lon (FONTE DA VERDADE). LatLng(lat, lon).
  final List<LatLng> _vertices = [];
  // Coordenada sob a mira (centro da câmera), recalculada no onPositionChanged.
  UtmCoordinate? _crosshairUtm;
  // Medição corrente (área/perímetro/vértices), recalculada a cada vértice.
  AreaMeasurement _measurement = AreaMeasurement.empty;
  // Medições salvas deste mapa (desenhadas no mapa quando visíveis).
  List<AreaMeasurementRecord> _saved = [];

  @override
  void initState() {
    super.initState();
    debugPrint('🟢 GEOPDF MAP v2 initState — map="${widget.map.title}" '
        'georef=${widget.map.isGeoreferenced} '
        'extent lat[${widget.map.minLat}..${widget.map.maxLat}] '
        'lon[${widget.map.minLon}..${widget.map.maxLon}]');
    _load();
  }

  @override
  void dispose() {
    _posSub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rendered = await GeoPdfRenderer.renderFirstPage(widget.map);

      GeoAffine? affine;
      if (widget.map.isGeoreferenced) {
        try {
          final bytes =
              await (await GeoPdfStore.fileFor(widget.map)).readAsBytes();
          final reg = GeoPdfGeoParser.parseBytes(bytes);
          affine = GeoAffine.fromRegistration(reg);
        } catch (_) {
          affine = null;
        }
      }

      if (!mounted) return;
      final w = rendered.width.toDouble();
      final h = rendered.height.toDouble();
      // Mesmo fator para os dois eixos (mantém aspect ratio). Latitude limitada a
      // 85 (sob 90) e longitude a 175 (sob 180); pegamos o menor para caber em
      // ambos os eixos sem clamp.
      final scale = math.min(85.0 / h, 175.0 / w);
      setState(() {
        _rendered = rendered;
        _affine = affine;
        _scale = scale;
        _bounds = LatLngBounds(
          _pixelToMapCoord(0, 0),
          _pixelToMapCoord(w, h),
        );
        _loading = false;
      });

      debugPrint('🟢 v2 _load done — bounds=$_bounds scale=$scale '
          'affine=${_affine != null} '
          'rendered=${_rendered?.width}x${_rendered?.height}');

      _loadSaved();
      _startGps();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _startGps() async {
    final status = await LocationService.ensureReady();
    if (!mounted) return;
    setState(() => _gpsStatus = status);
    if (status != GpsStatus.ready) return;

    _posSub?.cancel();
    _posSub = LocationService.positionStream().listen(_onPosition, onError: (_) {});
  }

  void _onPosition(Position pos) {
    if (!mounted) return;
    final utm = CoordinateService.toUtmSirgas2000(pos.latitude, pos.longitude);
    final uv = _affine?.toUV(pos.longitude, pos.latitude);

    setState(() {
      _position = pos;
      _utm = utm;
      _uv = uv;
    });

    final willCenter = _follow && _insideMap;
    debugPrint('🟢 v2 _onPosition lat=${pos.latitude.toStringAsFixed(6)} '
        'lon=${pos.longitude.toStringAsFixed(6)} uv=$uv '
        'insideMap=$_insideMap follow=$_follow willCenter=$willCenter');

    // Só auto-centraliza se a posição estiver DENTRO do mapa.
    if (willCenter) _centerOnGps();
  }

  /// Posição dentro da área do mapa (com pequena margem)?
  bool get _insideMap {
    if (_uv == null) return false;
    final u = _uv![0], v = _uv![1];
    return u >= -0.02 && u <= 1.02 && v >= -0.02 && v <= 1.02;
  }

  void _centerOnGps() {
    if (_uv == null || _rendered == null) return;
    final pt = _pixelToMapCoord(
        _uv![0] * _rendered!.width, _uv![1] * _rendered!.height);
    debugPrint('🟢 v2 _centerOnGps -> move camera to pt=$pt (uv=$_uv)');
    _mapController.move(pt, _mapController.camera.zoom);
  }

  void _onCenterButton() {
    if (_uv == null) {
      _snack('Ainda sem posição GPS.');
      return;
    }
    if (_insideMap) {
      setState(() => _follow = true);
      _centerOnGps();
    } else {
      final s = _offMapSentence();
      _snack('Você está fora deste mapa${s != null ? ' ($s)' : ''}.');
    }
  }

  void _fitToMap() {
    setState(() => _follow = false);
    _applyFit();
  }

  /// Enquadra o mapa inteiro na tela. Quando [setMinZoom], grava o zoom
  /// resultante como zoom mínimo (mapa inteiro = zoom-out máximo) e reconstrói
  /// o MapOptions (via setState) com minZoom/maxZoom calibrados.
  ///
  /// Forçamos o fit explicitamente porque o `initialCameraFit` do flutter_map
  /// 8.1.1 não aplica de forma confiável com CrsSimple. Passamos
  /// `minZoom: _permissiveMinZoom` ao CameraFit para que o fit NÃO seja clampado
  /// em 0 (o padrão dele) e calcule o zoom negativo real do enquadramento.
  void _applyFit({bool setMinZoom = false}) {
    if (_bounds == null) return;
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: _bounds!,
        padding: const EdgeInsets.all(16),
        minZoom: _permissiveMinZoom,
      ),
    );
    final z = _mapController.camera.zoom;
    debugPrint('🟢 v2 _applyFit — fitZoom=$z '
        'camCenter=${_mapController.camera.center} '
        'minZoom=$z maxZoom=${z + _zoomInRange} setMinZoom=$setMinZoom');
    if (setMinZoom && mounted) {
      setState(() => _fitZoom = z);
    }
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.black87),
    );
  }

  // --- Conversão mapa <-> geográfico (afim) --------------------------------

  /// Coordenada do mapa (CrsSimple) -> [lon, lat] graus, via afim INVERSA.
  /// mapCoord -> pixel (÷ _scale) -> uv -> lon/lat (GeoAffine.toLonLat).
  /// Retorna null se não houver afim/raster.
  List<double>? _mapCoordToLonLat(LatLng mapCoord) {
    if (_affine == null || _rendered == null) return null;
    final px = mapCoord.longitude / _scale;
    final py = mapCoord.latitude / _scale;
    final u = px / _rendered!.width;
    final v = py / _rendered!.height;
    return _affine!.toLonLat(u, v); // [lon, lat]
  }

  /// lat/lon graus -> coordenada do mapa (CrsSimple), MESMO pipeline do GPS:
  /// lon/lat -> uv (GeoAffine.toUV) -> pixel -> _pixelToMapCoord.
  LatLng? _latLonToMapCoord(double lat, double lon) {
    if (_affine == null || _rendered == null) return null;
    final uv = _affine!.toUV(lon, lat);
    return _pixelToMapCoord(uv[0] * _rendered!.width, uv[1] * _rendered!.height);
  }

  // --- Medição de área -----------------------------------------------------

  /// Recalcula a coordenada UTM sob a mira a partir do centro da câmera.
  /// Atualiza `_crosshairUtm` (não chama setState — o chamador decide).
  void _updateCrosshairUtm() {
    final lonLat = _mapCoordToLonLat(_mapController.camera.center);
    if (lonLat == null) {
      _crosshairUtm = null;
      return;
    }
    _crosshairUtm = CoordinateService.toUtmSirgas2000(lonLat[1], lonLat[0]);
  }

  /// Recalcula área/perímetro a partir dos vértices (lat/lon -> UTM).
  void _recomputeMeasurement() {
    _measurement = AreaCalculator.fromLatLon(
      _vertices.map((p) => <double>[p.latitude, p.longitude]).toList(),
    );
  }

  void _toggleMeasureMode() {
    setState(() {
      _measureMode = !_measureMode;
      if (_measureMode) {
        _follow = false; // libera navegação livre
        _updateCrosshairUtm();
      }
    });
    debugPrint('🟢 v2 medição ${_measureMode ? 'LIGADA' : 'desligada'} '
        '— vértices=${_vertices.length}');
  }

  void _addPoint() {
    final lonLat = _mapCoordToLonLat(_mapController.camera.center);
    if (lonLat == null) {
      _snack('Mapa sem georreferenciamento para medir.');
      return;
    }
    setState(() {
      _vertices.add(LatLng(lonLat[1], lonLat[0]));
      _recomputeMeasurement();
    });
    debugPrint('🟢 v2 +ponto #${_vertices.length} '
        'lat=${lonLat[1].toStringAsFixed(6)} lon=${lonLat[0].toStringAsFixed(6)} '
        '-> ${_measurement.hectares.toStringAsFixed(4)} ha');
  }

  void _undoPoint() {
    if (_vertices.isEmpty) return;
    setState(() {
      _vertices.removeLast();
      _recomputeMeasurement();
    });
    debugPrint('🟢 v2 desfazer -> ${_vertices.length} vértices');
  }

  Future<void> _clearMeasurement() async {
    if (_vertices.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Apagar medição?'),
        content: Text(
            'Isso remove os ${_vertices.length} vértices da medição atual.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red[700]),
            child: const Text('Apagar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      _vertices.clear();
      _recomputeMeasurement();
    });
    debugPrint('🟢 v2 medição apagada');
  }

  // --- Salvar / gerenciar medições -----------------------------------------

  Future<void> _loadSaved() async {
    final recs = await MeasurementStore.loadAll(widget.map.id);
    if (!mounted) return;
    setState(() => _saved = recs);
    debugPrint('🟢 v2 medições carregadas — ${recs.length}');
  }

  Future<void> _saveMeasurement() async {
    if (_vertices.length < 3) return;
    final defaultName =
        'Medição ${DateFormat('dd/MM HH:mm').format(DateTime.now())}';
    final name = await _promptName('Salvar medição', defaultName);
    if (name == null) return; // cancelado

    final now = DateTime.now().millisecondsSinceEpoch;
    final rec = AreaMeasurementRecord(
      id: now.toString(),
      name: name.trim().isEmpty ? defaultName : name.trim(),
      createdAtMillis: now,
      verticesLatLon:
          _vertices.map((p) => <double>[p.latitude, p.longitude]).toList(),
      areaSqMeters: _measurement.areaSqMeters,
      perimeterMeters: _measurement.perimeterMeters,
    );

    final recs = await MeasurementStore.add(widget.map.id, rec);
    if (!mounted) return;
    setState(() {
      _saved = recs;
      // Limpa a medição em andamento; permanece no modo medição.
      _vertices.clear();
      _recomputeMeasurement();
    });
    debugPrint('🟢 v2 medição salva "${rec.name}" '
        '${rec.hectares.toStringAsFixed(4)} ha — total ${recs.length}');
    _snack('Medição "${rec.name}" salva.');
  }

  /// Dialog com um campo de texto. Retorna o texto, ou null se cancelado.
  Future<String?> _promptName(String title, String initial) {
    final ctrl = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Nome da medição',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: _green),
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleSavedVisible(AreaMeasurementRecord rec) async {
    final updated = rec.copyWith(visible: !rec.visible);
    final recs = await MeasurementStore.update(widget.map.id, updated);
    if (!mounted) return;
    setState(() => _saved = recs);
  }

  Future<void> _renameSaved(AreaMeasurementRecord rec) async {
    final name = await _promptName('Renomear medição', rec.name);
    if (name == null || name.trim().isEmpty) return;
    final recs =
        await MeasurementStore.update(widget.map.id, rec.copyWith(name: name.trim()));
    if (!mounted) return;
    setState(() => _saved = recs);
  }

  Future<void> _deleteSaved(AreaMeasurementRecord rec) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Excluir medição?'),
        content: Text('"${rec.name}" será removida permanentemente.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red[700]),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final recs = await MeasurementStore.remove(widget.map.id, rec.id);
    if (!mounted) return;
    setState(() => _saved = recs);
    debugPrint('🟢 v2 medição excluída "${rec.name}" — total ${recs.length}');
  }

  // --- Exportar / importar KML ---------------------------------------------

  /// Gera o KML das medições, grava num arquivo temporário e abre o share
  /// sheet (WhatsApp, e-mail, Drive...). `baseName` vira o nome do .kml.
  Future<void> _exportKml(List<AreaMeasurementRecord> recs,
      {required String baseName}) async {
    if (recs.isEmpty) {
      _snack('Nada para exportar.');
      return;
    }
    try {
      final kml = KmlService.buildKml(recs,
          documentName: '${widget.map.title} — medições');
      final dir = await getTemporaryDirectory();
      final fileName = '${_sanitizeFileName(baseName)}.kml';
      final file = File(p.join(dir.path, fileName));
      await file.writeAsString(kml, flush: true);

      debugPrint('🟢 v2 KML exportado — ${recs.length} medição(ões) '
          '-> ${file.path}');
      await Share.shareXFiles(
        [
          XFile(file.path,
              mimeType: 'application/vnd.google-earth.kml+xml',
              name: fileName)
        ],
        subject: fileName,
      );
    } catch (e) {
      if (mounted) _snack('Não foi possível exportar o KML: $e');
    }
  }

  /// Abre o seletor, faz o parse do KML e salva cada polígono como medição
  /// (área/perímetro RECALCULADOS pelo AreaCalculator). Atualiza [_saved].
  Future<void> _importKml() async {
    FilePickerResult? picked;
    try {
      picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['kml', 'kmz'],
        withData: false,
      );
    } catch (e) {
      _snack('Falha ao abrir o seletor: $e');
      return;
    }
    if (picked == null || picked.files.isEmpty) return; // cancelado

    final f = picked.files.single;
    final path = f.path;
    if (f.name.toLowerCase().endsWith('.kmz')) {
      _snack('KMZ ainda não é suportado. Extraia o arquivo .kml de dentro do '
          '.kmz (ele é um .zip) e importe o .kml.');
      return;
    }
    if (path == null) {
      _snack('Não foi possível acessar o arquivo selecionado.');
      return;
    }

    String content;
    try {
      content = await File(path).readAsString();
    } catch (e) {
      _snack('Não foi possível ler o arquivo: $e');
      return;
    }

    List<KmlPolygon> polys;
    try {
      polys = KmlService.parse(content);
    } on FormatException catch (e) {
      _snack(e.message);
      return;
    } catch (e) {
      _snack('Erro ao interpretar o KML: $e');
      return;
    }

    if (polys.isEmpty) {
      _snack('Nenhum polígono encontrado neste KML.');
      return;
    }

    final base = DateTime.now().millisecondsSinceEpoch;
    var recs = _saved;
    int imported = 0, outside = 0;
    for (int i = 0; i < polys.length; i++) {
      final poly = polys[i];
      if (poly.verticesLatLon.length < 3) continue;
      final m = AreaCalculator.fromLatLon(poly.verticesLatLon);
      final name = (poly.name == null || poly.name!.trim().isEmpty)
          ? 'Importado ${i + 1}'
          : poly.name!.trim();
      final rec = AreaMeasurementRecord(
        id: '${base + i}',
        name: name,
        createdAtMillis: base + i,
        verticesLatLon: poly.verticesLatLon,
        areaSqMeters: m.areaSqMeters,
        perimeterMeters: m.perimeterMeters,
      );
      recs = await MeasurementStore.add(widget.map.id, rec);
      imported++;
      if (_isPolygonOutsideExtent(poly.verticesLatLon)) outside++;
    }

    if (!mounted) return;
    setState(() => _saved = recs);
    var msg = imported == 1
        ? '1 medição importada.'
        : '$imported medições importadas.';
    if (outside > 0) {
      msg += outside == 1
          ? ' 1 está fora deste mapa.'
          : ' $outside estão fora deste mapa.';
    }
    _snack(msg);
    debugPrint('🟢 v2 KML importado — total=$imported fora=$outside '
        'salvas=${recs.length}');
  }

  /// Centroide do polígono fora do extent geográfico do mapa aberto?
  bool _isPolygonOutsideExtent(List<List<double>> verts) {
    final m = widget.map;
    if (!m.hasExtent || verts.isEmpty) return false;
    double sLat = 0, sLon = 0;
    for (final p in verts) {
      sLat += p[0];
      sLon += p[1];
    }
    final lat = sLat / verts.length, lon = sLon / verts.length;
    return lat < m.minLat! ||
        lat > m.maxLat! ||
        lon < m.minLon! ||
        lon > m.maxLon!;
  }

  static String _sanitizeFileName(String name) {
    final s = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_').trim();
    return s.isEmpty ? 'medicoes' : s;
  }

  void _openMeasurementsSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        // O sheet reflete _saved (atualizado por setState da page) sempre que
        // reconstruído; usamos StatefulBuilder p/ refrescar após cada ação.
        return StatefulBuilder(
          builder: (ctx, setSheet) {
            Future<void> refresh(Future<void> Function() action) async {
              await action();
              setSheet(() {});
            }

            return SafeArea(
              top: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.6,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                      child: Text('Medições salvas (${_saved.length})',
                          style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: _green)),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                      child: Row(
                        children: [
                          TextButton.icon(
                            icon: const Icon(Icons.file_upload_outlined,
                                size: 20),
                            label: const Text('Importar KML'),
                            style:
                                TextButton.styleFrom(foregroundColor: _green),
                            onPressed: () {
                              Navigator.pop(ctx);
                              _importKml();
                            },
                          ),
                          const Spacer(),
                          TextButton.icon(
                            icon: const Icon(Icons.ios_share, size: 18),
                            label: const Text('Exportar todas'),
                            style: TextButton.styleFrom(
                                foregroundColor: _savedColor),
                            onPressed: _saved.isEmpty
                                ? null
                                : () => _exportKml(_saved,
                                    baseName: '${widget.map.title} - medicoes'),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    if (_saved.isEmpty)
                      const Padding(
                        padding: EdgeInsets.fromLTRB(20, 12, 20, 24),
                        child: Text(
                            'Nenhuma medição salva neste mapa.\nMeça uma área '
                            'e toque em "Salvar medição".',
                            style: TextStyle(color: Colors.black54)),
                      )
                    else
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          padding: const EdgeInsets.only(bottom: 8),
                          itemCount: _saved.length,
                          separatorBuilder: (_, __) =>
                              const Divider(height: 1),
                          itemBuilder: (_, i) =>
                              _savedTile(_saved[i], refresh),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _savedTile(
      AreaMeasurementRecord rec, Future<void> Function(Future<void> Function()) refresh) {
    return ListTile(
      leading: Icon(Icons.square_foot,
          color: rec.visible ? _savedColor : Colors.black26),
      title: Text(rec.name,
          maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${_nfHa.format(rec.hectares)} ha  ·  '
        '${DateFormat('dd/MM/yyyy HH:mm').format(rec.createdAt)}',
        style: const TextStyle(fontSize: 12),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: Icon(rec.visible ? Icons.visibility : Icons.visibility_off),
            color: rec.visible ? _green : Colors.black38,
            tooltip: rec.visible ? 'Ocultar no mapa' : 'Mostrar no mapa',
            onPressed: () => refresh(() => _toggleSavedVisible(rec)),
          ),
          PopupMenuButton<String>(
            tooltip: 'Mais',
            onSelected: (v) {
              if (v == 'rename') refresh(() => _renameSaved(rec));
              if (v == 'export') {
                _exportKml([rec], baseName: rec.name);
              }
              if (v == 'delete') refresh(() => _deleteSaved(rec));
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'rename', child: Text('Renomear')),
              PopupMenuItem(value: 'export', child: Text('Exportar KML')),
              PopupMenuItem(value: 'delete', child: Text('Excluir')),
            ],
          ),
        ],
      ),
    );
  }

  // --- fora do mapa: distância e direção -----------------------------------

  /// Abreviação cardinal de onde o usuário está em relação ao mapa (ex.: 'SO').
  String? _offMapCardinal() {
    final m = widget.map;
    if (_position == null || !m.hasExtent) return null;
    final lat = _position!.latitude, lon = _position!.longitude;
    var c = '';
    if (lat < m.minLat!) {
      c += 'S';
    } else if (lat > m.maxLat!) {
      c += 'N';
    }
    if (lon < m.minLon!) {
      c += 'O';
    } else if (lon > m.maxLon!) {
      c += 'L';
    }
    return c.isEmpty ? null : c;
  }

  /// Distância (m) do usuário ao ponto mais próximo do extent do mapa.
  double? _offMapDistanceMeters() {
    final m = widget.map;
    if (_position == null || !m.hasExtent) return null;
    final lat = _position!.latitude, lon = _position!.longitude;
    final nLat = lat.clamp(m.minLat!, m.maxLat!);
    final nLon = lon.clamp(m.minLon!, m.maxLon!);
    return Geolocator.distanceBetween(lat, lon, nLat, nLon);
  }

  String _formatDistance(double m) {
    if (m >= 10000) return '${(m / 1000).toStringAsFixed(0)} km';
    if (m >= 1000) return '${(m / 1000).toStringAsFixed(1)} km';
    return '${m.toStringAsFixed(0)} m';
  }

  /// Chip curto, ex.: "~63 km · S".
  String? _offMapChipLabel() {
    final d = _offMapDistanceMeters();
    if (d == null) return null;
    final c = _offMapCardinal();
    return '~${_formatDistance(d)}${c != null ? ' · $c' : ''}';
  }

  /// Frase, ex.: "~63 km ao sul".
  String? _offMapSentence() {
    final d = _offMapDistanceMeters();
    if (d == null) return null;
    final c = _offMapCardinal();
    final dir = c != null ? _dirWords[c] : null;
    return '~${_formatDistance(d)}${dir != null ? ' $dir' : ''}';
  }

  // --- build ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.map.title} · v2',
            style: const TextStyle(color: _green, fontWeight: FontWeight.bold),
            overflow: TextOverflow.ellipsis),
        iconTheme: const IconThemeData(color: _green),
        backgroundColor: Colors.white,
        actions: [
          if (!_loading && _error == null) ...[
            if (_saved.isNotEmpty)
              IconButton(
                icon: Badge(
                  label: Text('${_saved.length}'),
                  backgroundColor: _savedColor,
                  child: const Icon(Icons.layers, color: _green),
                ),
                tooltip: 'Medições salvas',
                onPressed: _openMeasurementsSheet,
              ),
            IconButton(
              icon: Icon(Icons.straighten,
                  color: _measureMode ? Colors.white : _green),
              style: _measureMode
                  ? IconButton.styleFrom(backgroundColor: _green)
                  : null,
              tooltip: _measureMode ? 'Sair da medição' : 'Medir área',
              onPressed: _toggleMeasureMode,
            ),
            IconButton(
              icon: const Icon(Icons.fit_screen, color: _green),
              tooltip: 'Enquadrar mapa',
              onPressed: _fitToMap,
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, color: _green),
              tooltip: 'Mais',
              onSelected: (v) {
                if (v == 'import') _importKml();
                if (v == 'measurements') _openMeasurementsSheet();
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'import',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.file_upload_outlined),
                    title: Text('Importar KML'),
                  ),
                ),
                if (_saved.isNotEmpty)
                  const PopupMenuItem(
                    value: 'measurements',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.layers),
                      title: Text('Medições salvas'),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
      body: _buildBody(),
      // No modo medição o FAB do GPS some (auto-follow desligado e a barra
      // inferior ocupa a área); fora dele, a tela continua como hoje.
      floatingActionButton: (!_loading && _error == null && !_measureMode)
          ? FloatingActionButton(
              backgroundColor: _green,
              onPressed: _onCenterButton,
              tooltip: 'Centralizar no GPS',
              child: Icon(
                _follow && _insideMap
                    ? Icons.my_location
                    : Icons.location_searching,
                color: Colors.white,
              ),
            )
          : null,
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: _green),
            SizedBox(height: 16),
            Text('Renderizando mapa...',
                style: TextStyle(color: Colors.black54)),
          ],
        ),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.error_outline, size: 64, color: Colors.red[700]),
              const SizedBox(height: 16),
              const Text('Não foi possível abrir o mapa',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(_error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13, color: Colors.black54)),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                icon: const Icon(Icons.refresh),
                label: const Text('Tentar novamente'),
                style: ElevatedButton.styleFrom(backgroundColor: _green),
                onPressed: _load,
              ),
            ],
          ),
        ),
      );
    }

    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            crs: const CrsSimple(),
            initialCameraFit: CameraFit.bounds(
              bounds: _bounds!,
              padding: const EdgeInsets.all(16),
              // Sem este piso, o CameraFit clampa o fit em 0 e o mapa abre
              // 256× ampliado (ver _applyFit / _permissiveMinZoom).
              minZoom: _permissiveMinZoom,
            ),
            // Trava o CENTRO da câmera dentro da imagem. Usamos containCenter
            // (não contain) porque, quando o mapa cabe inteiro na tela, contain
            // retorna null e deixa a câmera escapar; containCenter nunca falha.
            cameraConstraint: CameraConstraint.containCenter(bounds: _bounds!),
            // Antes de calibrar (_fitZoom null) usamos o piso permissivo para a
            // câmera não clampar o fit em 0. Depois do _applyFit, minZoom vira o
            // zoom de enquadramento (zoom-out trava no mapa inteiro) e maxZoom
            // libera zoom-IN até _fitZoom + _zoomInRange.
            minZoom: _fitZoom ?? _permissiveMinZoom,
            maxZoom: _fitZoom != null ? _fitZoom! + _zoomInRange : 8.0,
            // Gestos: arrastar, pinça, duplo-toque e scroll do mouse. (O padrão
            // já é InteractiveFlag.all; deixamos explícito p/ não regredir.)
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.drag |
                  InteractiveFlag.flingAnimation |
                  InteractiveFlag.pinchMove |
                  InteractiveFlag.pinchZoom |
                  InteractiveFlag.doubleTapZoom |
                  InteractiveFlag.doubleTapDragZoom |
                  InteractiveFlag.scrollWheelZoom,
            ),
            backgroundColor: const Color(0xFFE0E0E0),
            onMapReady: () {
              final z = _mapController.camera.zoom;
              final c = _mapController.camera.center;
              debugPrint('🟢 v2 onMapReady (pré-fit) — camZoom=$z camCenter=$c');
              // initialCameraFit não aplicou de forma confiável (CrsSimple no
              // flutter_map 8.1.1): a câmera vem nos defaults. Forçamos o fit
              // depois do primeiro frame (tamanho já conhecido) e só então
              // gravamos o zoom de enquadramento como minZoom.
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _applyFit(setMinZoom: true);
              });
            },
            onPositionChanged: (camera, hasGesture) {
              debugPrint('🟢 v2 onPositionChanged — zoom=${camera.zoom} '
                  'minZoom=${_fitZoom ?? _permissiveMinZoom} '
                  'maxZoom=${_fitZoom != null ? _fitZoom! + _zoomInRange : 8.0} '
                  'hasGesture=$hasGesture');
              if (hasGesture && _follow) {
                setState(() => _follow = false);
              }
              // Modo medição: a coordenada sob a mira (centro da câmera)
              // acompanha o mapa em tempo real.
              if (_measureMode) {
                _updateCrosshairUtm();
                setState(() {});
              }
            },
          ),
          children: [
            OverlayImageLayer(
              overlayImages: [
                OverlayImage(
                  bounds: _bounds!,
                  imageProvider: FileImage(_rendered!.imageFile),
                ),
              ],
            ),
            // Medições salvas visíveis (sempre desenhadas, azul + label).
            ..._buildSavedLayers(),
            // Medição: polígono preenchido (3+), linhas e vértices.
            if (_measureMode) ..._buildMeasureLayers(),
            MarkerLayer(markers: _buildMarkers()),
          ],
        ),
        // Mira fixa no centro (overlay de tela, NÃO se move com o mapa).
        if (_measureMode) const Center(child: Crosshair()),
        // Painel inferior: medição (no modo) ou coordenada GPS (fora dele).
        // SafeArea(top:false) afasta o painel da barra de navegação do sistema.
        Positioned(
          left: 8,
          right: 8,
          bottom: 0,
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.only(bottom: 8),
            child: _measureMode
                ? MeasureToolbar(
                    measurement: _measurement,
                    crosshairUtm: _crosshairUtm,
                    onAddPoint: _addPoint,
                    onUndo: _undoPoint,
                    onClear: _clearMeasurement,
                    onSave: _saveMeasurement,
                  )
                : _buildGpsPanel(),
          ),
        ),
      ],
    );
  }

  /// Camadas das medições salvas (visíveis): polígono azul semitransparente,
  /// contorno e um label discreto (nome · área) no centroide.
  List<Widget> _buildSavedLayers() {
    if (_saved.isEmpty || _affine == null || _rendered == null) {
      return const [];
    }
    final polygons = <Polygon>[];
    final labels = <Marker>[];

    for (final rec in _saved) {
      if (!rec.visible) continue;
      final pts = <LatLng>[];
      for (final v in rec.verticesLatLon) {
        final p = _latLonToMapCoord(v[0], v[1]);
        if (p != null) pts.add(p);
      }
      if (pts.length < 3) continue;

      polygons.add(Polygon(
        points: pts,
        color: _savedColor.withOpacity(0.18),
        borderColor: _savedColor,
        borderStrokeWidth: 2,
      ));

      // Centroide simples (média dos vértices) para ancorar o label.
      double sx = 0, sy = 0;
      for (final p in pts) {
        sx += p.longitude;
        sy += p.latitude;
      }
      final center = LatLng(sy / pts.length, sx / pts.length);
      labels.add(Marker(
        point: center,
        width: 130,
        height: 34,
        child: _savedLabel(rec),
      ));
    }

    if (polygons.isEmpty) return const [];
    return [
      PolygonLayer(polygons: polygons),
      MarkerLayer(markers: labels),
    ];
  }

  Widget _savedLabel(AreaMeasurementRecord rec) {
    return Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: _savedColor.withOpacity(0.88),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(rec.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.bold)),
          Text('${_nfHa.format(rec.hectares)} ha',
              style: const TextStyle(color: Colors.white, fontSize: 10)),
        ],
      ),
    );
  }

  /// Camadas do polígono de medição. Os vértices (lat/lon) são convertidos
  /// para coordenada de mapa na hora de desenhar (_latLonToMapCoord).
  List<Widget> _buildMeasureLayers() {
    final pts = <LatLng>[];
    for (final v in _vertices) {
      final p = _latLonToMapCoord(v.latitude, v.longitude);
      if (p != null) pts.add(p);
    }
    if (pts.isEmpty) return const [];

    return [
      if (pts.length >= 3)
        PolygonLayer(
          polygons: [
            Polygon(
              points: pts,
              color: _green.withOpacity(0.22),
              borderColor: _green,
              borderStrokeWidth: 2,
            ),
          ],
        ),
      if (pts.length >= 2)
        PolylineLayer(
          polylines: [
            Polyline(
              points: pts.length >= 3 ? [...pts, pts.first] : pts,
              color: _green,
              strokeWidth: 2.5,
            ),
          ],
        ),
      MarkerLayer(
        markers: [
          for (final p in pts)
            Marker(
              point: p,
              width: 14,
              height: 14,
              child: _vertexMarker(),
            ),
        ],
      ),
    ];
  }

  Widget _vertexMarker() {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(color: _green, width: 3),
      ),
    );
  }

  List<Marker> _buildMarkers() {
    if (_uv == null || _rendered == null) return [];
    final w = _rendered!.width.toDouble();
    final h = _rendered!.height.toDouble();

    if (_insideMap) {
      final pt = _pixelToMapCoord(_uv![0] * w, _uv![1] * h);
      return [
        Marker(point: pt, width: 26, height: 26, child: _gpsMarker()),
      ];
    }

    // Fora do mapa: indicador na borda apontando a direção da posição.
    final cu = _uv![0].clamp(0.0, 1.0);
    final cv = _uv![1].clamp(0.0, 1.0);
    final pt = _pixelToMapCoord(cu * w, cv * h);
    // Ângulo a partir do "norte" (v para cima), no sentido horário.
    final angle = math.atan2(_uv![0] - 0.5, _uv![1] - 0.5);
    return [
      Marker(point: pt, width: 40, height: 40, child: _edgeIndicator(angle)),
    ];
  }

  Widget _gpsMarker() {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.blue,
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(0.4),
              blurRadius: 4,
              offset: const Offset(0, 2)),
        ],
      ),
    );
  }

  Widget _edgeIndicator(double angle) {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.orange[700],
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(0.4),
              blurRadius: 4,
              offset: const Offset(0, 2)),
        ],
      ),
      child: Transform.rotate(
        angle: angle,
        child: const Icon(Icons.navigation, color: Colors.white, size: 22),
      ),
    );
  }

  Widget _buildGpsPanel() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.78),
        borderRadius: BorderRadius.circular(12),
      ),
      child: _buildPanelContent(),
    );
  }

  Widget _buildPanelContent() {
    if (_gpsStatus == GpsStatus.serviceDisabled) {
      return _panelMessage(
        Icons.location_off,
        'Localização desligada',
        'Ative o GPS para ver sua posição.',
        actionLabel: 'Abrir ajustes',
        onAction: LocationService.openLocationSettings,
      );
    }
    if (_gpsStatus == GpsStatus.denied) {
      return _panelMessage(
        Icons.location_disabled,
        'Permissão de localização negada',
        'Conceda a permissão para usar o GPS.',
        actionLabel: 'Tentar de novo',
        onAction: () async {
          await _startGps();
          return true;
        },
      );
    }
    if (_gpsStatus == GpsStatus.deniedForever) {
      return _panelMessage(
        Icons.location_disabled,
        'Permissão bloqueada',
        'Habilite a localização nas configurações do app.',
        actionLabel: 'Abrir configurações',
        onAction: LocationService.openAppSettings,
      );
    }
    if (_position == null || _utm == null) {
      return _panelMessage(Icons.gps_not_fixed, 'Obtendo posição GPS...', null);
    }

    final utm = _utm!;
    final pos = _position!;
    final outside = !_insideMap;
    final chip = outside ? _offMapChipLabel() : null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(outside ? Icons.location_searching : Icons.gps_fixed,
                color: outside ? Colors.orangeAccent : Colors.lightGreenAccent,
                size: 18),
            const SizedBox(width: 6),
            Text('UTM SIRGAS 2000 — zona ${utm.zoneLabel}',
                style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.w600)),
            const Spacer(),
            if (chip != null)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.orange[800],
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('fora do mapa · $chip',
                    style: const TextStyle(color: Colors.white, fontSize: 11)),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'E ${_nf.format(utm.easting)}   N ${_nf.format(utm.northing)}',
          style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.bold,
              fontFeatures: [FontFeature.tabularFigures()]),
        ),
        const SizedBox(height: 2),
        Text(
          'lat ${pos.latitude.toStringAsFixed(6)}  '
          'lon ${pos.longitude.toStringAsFixed(6)}  '
          '±${pos.accuracy.toStringAsFixed(0)} m',
          style: const TextStyle(color: Colors.white60, fontSize: 11),
        ),
      ],
    );
  }

  Widget _panelMessage(IconData icon, String title, String? subtitle,
      {String? actionLabel, Future<bool> Function()? onAction}) {
    return Row(
      children: [
        Icon(icon, color: Colors.white70, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600)),
              if (subtitle != null)
                Text(subtitle,
                    style:
                        const TextStyle(color: Colors.white60, fontSize: 11)),
            ],
          ),
        ),
        if (actionLabel != null && onAction != null)
          TextButton(
            onPressed: () async {
              await onAction();
            },
            child: Text(actionLabel,
                style: const TextStyle(color: Colors.lightGreenAccent)),
          ),
      ],
    );
  }
}
