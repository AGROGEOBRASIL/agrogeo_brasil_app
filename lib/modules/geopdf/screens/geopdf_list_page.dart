// lib/modules/geopdf/screens/geopdf_list_page.dart
//
// Lista os GeoPDFs importados (offline) e permite importar novos e excluir.
// O visualizador de mapa (flutter_map + raster) é plugado na Etapa 3; por
// enquanto o toque abre os detalhes do georreferenciamento.

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/geopdf_map.dart';
import '../services/geopdf_importer.dart';
import '../services/geopdf_renderer.dart';
import '../services/geopdf_store.dart';
import 'geopdf_map_page.dart';

class GeoPdfListPage extends StatefulWidget {
  const GeoPdfListPage({super.key});

  @override
  State<GeoPdfListPage> createState() => _GeoPdfListPageState();
}

class _GeoPdfListPageState extends State<GeoPdfListPage> {
  static const Color _green = Color(0xFF388E3C);

  List<GeoPdfMap> _maps = [];
  bool _loading = true;
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final maps = await GeoPdfStore.loadAll();
    if (!mounted) return;
    setState(() {
      _maps = maps;
      _loading = false;
    });
  }

  Future<void> _import() async {
    if (_importing) return;
    setState(() => _importing = true);

    final result = await GeoPdfImporter.importFromPicker();

    if (!mounted) return;
    setState(() => _importing = false);

    if (result.cancelled) return;

    if (result.isSuccess) {
      await _reload();
      if (!mounted) return;
      final map = result.map!;
      _snack(
        map.isGeoreferenced
            ? 'Mapa importado: ${map.title}'
            : 'Importado sem georreferenciamento — '
                '${map.georefError ?? 'ISO32000 ausente'}',
        color: map.isGeoreferenced ? _green : Colors.orange[800]!,
      );
    } else {
      _snack('Erro: ${result.error}', color: Colors.red[700]!);
    }
  }

  Future<void> _confirmDelete(GeoPdfMap map) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Excluir mapa'),
        content: Text('Remover "${map.title}" deste aparelho?'),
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
    if (ok == true) {
      await GeoPdfRenderer.clearCacheFor(map);
      await GeoPdfStore.remove(map);
      await _reload();
      if (mounted) _snack('Mapa excluído', color: Colors.grey[800]!);
    }
  }

  void _openMap(GeoPdfMap map) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => GeoPdfMapPage(map: map)),
    );
  }

  void _showDetails(GeoPdfMap map) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(map.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _detailRow('Arquivo', map.fileName),
            _detailRow('Tamanho', _formatSize(map.sizeBytes)),
            _detailRow('Importado em', _formatDate(map.importedAt)),
            _detailRow('Georreferenciado',
                map.isGeoreferenced ? 'Sim (EPSG:${map.epsg})' : 'Não'),
            if (!map.isGeoreferenced && map.georefError != null)
              _detailRow('Motivo', map.georefError!),
            if (map.hasExtent) ...[
              const SizedBox(height: 8),
              const Text('Extensão (lat/lon):',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              _detailRow('Lat', '${map.minLat!.toStringAsFixed(6)} '
                  '.. ${map.maxLat!.toStringAsFixed(6)}'),
              _detailRow('Lon', '${map.minLon!.toStringAsFixed(6)} '
                  '.. ${map.maxLon!.toStringAsFixed(6)}'),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Fechar'),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.map, size: 18),
            label: const Text('Abrir mapa'),
            style: ElevatedButton.styleFrom(backgroundColor: _green),
            onPressed: () {
              Navigator.pop(ctx);
              _openMap(map);
            },
          ),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: RichText(
          text: TextSpan(
            style: const TextStyle(fontSize: 13, color: Colors.black87),
            children: [
              TextSpan(
                  text: '$label: ',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              TextSpan(text: value),
            ],
          ),
        ),
      );

  void _snack(String msg, {required Color color}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: color),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mapas de Campo',
            style: TextStyle(color: _green, fontWeight: FontWeight.bold)),
        iconTheme: const IconThemeData(color: _green),
        backgroundColor: Colors.white,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: _green))
          : _maps.isEmpty
              ? _buildEmptyState()
              : RefreshIndicator(
                  color: _green,
                  onRefresh: _reload,
                  child: ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: _maps.length,
                    separatorBuilder: (_, idx) => const SizedBox(height: 8),
                    itemBuilder: (_, i) => _buildMapCard(_maps[i]),
                  ),
                ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: _green,
        onPressed: _importing ? null : _import,
        icon: _importing
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white)),
              )
            : const Icon(Icons.add_location_alt, color: Colors.white),
        label: Text(_importing ? 'Importando...' : 'Importar GeoPDF',
            style: const TextStyle(color: Colors.white)),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.map_outlined, size: 72, color: Colors.grey[400]),
            const SizedBox(height: 16),
            Text('Nenhum mapa importado',
                style: TextStyle(fontSize: 18, color: Colors.grey[700])),
            const SizedBox(height: 8),
            Text(
              'Toque em "Importar GeoPDF" para adicionar um mapa gerado no QGIS.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: Colors.grey[600]),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMapCard(GeoPdfMap map) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: CircleAvatar(
          backgroundColor:
              map.isGeoreferenced ? _green.withOpacity(0.15) : Colors.orange[50],
          child: Icon(
            map.isGeoreferenced ? Icons.map : Icons.warning_amber_rounded,
            color: map.isGeoreferenced ? _green : Colors.orange[800],
          ),
        ),
        title: Text(map.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(
          '${_formatSize(map.sizeBytes)}  •  ${_formatDate(map.importedAt)}'
          '${map.isGeoreferenced ? '  •  EPSG:${map.epsg}' : '  •  sem georref.'}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12),
        ),
        trailing: PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert),
          onSelected: (value) {
            switch (value) {
              case 'detalhes':
                _showDetails(map);
                break;
              case 'excluir':
                _confirmDelete(map);
                break;
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(
              value: 'detalhes',
              child: ListTile(
                leading: Icon(Icons.info_outline),
                title: Text('Detalhes'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
            PopupMenuItem(
              value: 'excluir',
              child: ListTile(
                leading: Icon(Icons.delete_outline, color: Colors.red),
                title: Text('Excluir'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ],
        ),
        onTap: () => _openMap(map),
      ),
    );
  }

  // --- formatação ----------------------------------------------------------

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String _formatDate(DateTime d) => DateFormat('dd/MM/yyyy HH:mm').format(d);
}
