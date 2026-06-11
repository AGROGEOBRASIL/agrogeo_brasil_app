// lib/modules/geopdf/screens/geopdf_map_page.dart
//
// Visualizador do GeoPDF: rasteriza a página (pdfx) e exibe num flutter_map
// com CRS.simple + overlay da imagem, permitindo pan/zoom.
//
// Sistema de coordenadas do mapa (CrsSimple): LatLng(lat = y, lng = x) em
// PIXELS da imagem renderizada. Origem (0,0) no canto inferior-esquerdo; o topo
// da imagem (linha 0 do PDF) fica em lat = height. A Etapa 4 plota o GPS aqui
// convertendo lat/lon -> (u,v) normalizado -> pixel (u*width, v*height).

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/geopdf_map.dart';
import '../services/geopdf_renderer.dart';

class GeoPdfMapPage extends StatefulWidget {
  final GeoPdfMap map;
  const GeoPdfMapPage({super.key, required this.map});

  @override
  State<GeoPdfMapPage> createState() => _GeoPdfMapPageState();
}

class _GeoPdfMapPageState extends State<GeoPdfMapPage> {
  static const Color _green = Color(0xFF388E3C);

  final MapController _mapController = MapController();

  RenderedPage? _rendered;
  LatLngBounds? _bounds;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rendered = await GeoPdfRenderer.renderFirstPage(widget.map);
      if (!mounted) return;
      setState(() {
        _rendered = rendered;
        _bounds = LatLngBounds(
          const LatLng(0, 0),
          LatLng(rendered.height.toDouble(), rendered.width.toDouble()),
        );
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _fitToMap() {
    if (_bounds == null) return;
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: _bounds!,
        padding: const EdgeInsets.all(16),
      ),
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

    return FlutterMap(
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
      ],
    );
  }
}
