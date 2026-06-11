// lib/modules/geopdf/screens/geopdf_map_page.dart
//
// Visualizador do GeoPDF: rasteriza a página (pdfx) e exibe num flutter_map
// com CRS.simple + overlay da imagem. Plota a posição GPS em tempo real sobre
// o mapa e mostra a coordenada atual em UTM SIRGAS 2000 num painel fixo.
//
// Coordenadas do mapa (CrsSimple): LatLng(lat = y, lng = x) em PIXELS da
// imagem renderizada; origem (0,0) no canto inferior-esquerdo. O GPS é plotado
// convertendo lat/lon -> (u,v) normalizado (afim) -> pixel (u*width, v*height).
// O painel UTM usa o pipeline de ponto (lat/lon -> proj4dart), independente do
// mapa — útil para conferência de vértices mesmo fora da área do PDF.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../models/geopdf_map.dart';
import '../services/coordinate_service.dart';
import '../services/geopdf_geo_parser.dart';
import '../services/geopdf_renderer.dart';
import '../services/geopdf_store.dart';
import '../services/location_service.dart';

class GeoPdfMapPage extends StatefulWidget {
  final GeoPdfMap map;
  const GeoPdfMapPage({super.key, required this.map});

  @override
  State<GeoPdfMapPage> createState() => _GeoPdfMapPageState();
}

class _GeoPdfMapPageState extends State<GeoPdfMapPage> {
  static const Color _green = Color(0xFF388E3C);
  static final NumberFormat _nf = NumberFormat('#,##0.00', 'pt_BR');

  final MapController _mapController = MapController();

  RenderedPage? _rendered;
  LatLngBounds? _bounds;
  GeoAffine? _affine;
  bool _loading = true;
  String? _error;

  // GPS
  StreamSubscription<Position>? _posSub;
  GpsStatus? _gpsStatus;
  Position? _position;
  UtmCoordinate? _utm;
  List<double>? _uv; // (u,v) normalizado da posição atual
  bool _follow = true; // centraliza no GPS até o usuário arrastar o mapa

  @override
  void initState() {
    super.initState();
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

      // Georreferenciamento (afim) — só se o PDF tiver.
      GeoAffine? affine;
      if (widget.map.isGeoreferenced) {
        try {
          final bytes = await (await GeoPdfStore.fileFor(widget.map)).readAsBytes();
          final reg = GeoPdfGeoParser.parseBytes(bytes);
          affine = GeoAffine.fromRegistration(reg);
        } catch (_) {
          affine = null; // sem afim: mostra mapa e UTM, mas sem marcador.
        }
      }

      if (!mounted) return;
      setState(() {
        _rendered = rendered;
        _affine = affine;
        _bounds = LatLngBounds(
          const LatLng(0, 0),
          LatLng(rendered.height.toDouble(), rendered.width.toDouble()),
        );
        _loading = false;
      });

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
    _posSub = LocationService.positionStream().listen(
      _onPosition,
      onError: (_) {},
    );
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

    if (_follow) _centerOnGps();
  }

  /// Ponto do marcador no espaço do mapa (pixels), ou null se indisponível.
  LatLng? _markerPoint() {
    if (_uv == null || _rendered == null) return null;
    return LatLng(_uv![1] * _rendered!.height, _uv![0] * _rendered!.width);
  }

  /// Posição dentro da área do mapa (com pequena margem)?
  bool get _insideMap {
    if (_uv == null) return false;
    final u = _uv![0], v = _uv![1];
    return u >= -0.02 && u <= 1.02 && v >= -0.02 && v <= 1.02;
  }

  void _centerOnGps() {
    final pt = _markerPoint();
    if (pt == null) return;
    final zoom = _mapController.camera.zoom;
    _mapController.move(pt, zoom);
  }

  void _onCenterButton() {
    setState(() => _follow = true);
    if (_markerPoint() != null) {
      _centerOnGps();
    }
  }

  void _fitToMap() {
    if (_bounds == null) return;
    setState(() => _follow = false);
    _mapController.fitCamera(
      CameraFit.bounds(bounds: _bounds!, padding: const EdgeInsets.all(16)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.map.title,
            style: const TextStyle(color: _green, fontWeight: FontWeight.bold),
            overflow: TextOverflow.ellipsis),
        iconTheme: const IconThemeData(color: _green),
        backgroundColor: Colors.white,
        actions: [
          if (!_loading && _error == null)
            IconButton(
              icon: const Icon(Icons.fit_screen, color: _green),
              tooltip: 'Enquadrar mapa',
              onPressed: _fitToMap,
            ),
        ],
      ),
      body: _buildBody(),
      floatingActionButton: (!_loading && _error == null)
          ? FloatingActionButton(
              backgroundColor: _green,
              onPressed: _onCenterButton,
              tooltip: 'Centralizar no GPS',
              child: Icon(
                _follow ? Icons.my_location : Icons.location_searching,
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
                  style:
                      TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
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

    final markerPt = _insideMap ? _markerPoint() : null;

    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            crs: const CrsSimple(),
            initialCameraFit: CameraFit.bounds(
              bounds: _bounds!,
              padding: const EdgeInsets.all(16),
            ),
            minZoom: -5,
            maxZoom: 8,
            backgroundColor: const Color(0xFFE0E0E0),
            onPositionChanged: (camera, hasGesture) {
              if (hasGesture && _follow) {
                setState(() => _follow = false);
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
            if (markerPt != null)
              MarkerLayer(
                markers: [
                  Marker(
                    point: markerPt,
                    width: 26,
                    height: 26,
                    child: _gpsMarker(),
                  ),
                ],
              ),
          ],
        ),
        Positioned(left: 8, right: 8, bottom: 8, child: _buildGpsPanel()),
      ],
    );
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
    // Estados sem posição.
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
      return _panelMessage(
        Icons.gps_not_fixed,
        'Obtendo posição GPS...',
        null,
      );
    }

    // Com posição: coordenada UTM SIRGAS 2000.
    final utm = _utm!;
    final pos = _position!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.gps_fixed, color: Colors.lightGreenAccent, size: 18),
            const SizedBox(width: 6),
            Text('UTM SIRGAS 2000 — zona ${utm.zoneLabel}',
                style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.w600)),
            const Spacer(),
            if (!_insideMap)
              const Text('fora do mapa',
                  style: TextStyle(color: Colors.orangeAccent, fontSize: 11)),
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
