// lib/modules/geopdf/widgets/measure_toolbar.dart
//
// UI do modo de medição de área (estilo Avenza): painel de resultado em tempo
// real (área em ha e m², perímetro, nº de vértices) + barra de ferramentas
// (adicionar ponto, desfazer, limpar). Recebe os dados já calculados e dispara
// callbacks; toda a lógica de medição fica na GeoPdfMapPage.

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/area_calculator.dart';
import '../services/coordinate_service.dart';

class MeasureToolbar extends StatelessWidget {
  static const Color _green = Color(0xFF388E3C);
  static final NumberFormat _nfArea = NumberFormat('#,##0.00', 'pt_BR');
  static final NumberFormat _nfHa = NumberFormat('#,##0.0000', 'pt_BR');
  static final NumberFormat _nfM = NumberFormat('#,##0.0', 'pt_BR');

  /// Medição atual (área/perímetro/vértices).
  final AreaMeasurement measurement;

  /// Coordenada sob a mira, em UTM SIRGAS 2000 (null até calcular).
  final UtmCoordinate? crosshairUtm;

  final VoidCallback onAddPoint;
  final VoidCallback onUndo;
  final VoidCallback onClear;

  const MeasureToolbar({
    super.key,
    required this.measurement,
    required this.crosshairUtm,
    required this.onAddPoint,
    required this.onUndo,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final hasVertices = measurement.vertexCount > 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _resultPanel(),
        const SizedBox(height: 8),
        _toolbar(hasVertices),
      ],
    );
  }

  Widget _resultPanel() {
    final m = measurement;
    final utm = crosshairUtm;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.78),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Coordenada sob a mira.
          Row(
            children: [
              const Icon(Icons.add_location_alt,
                  color: Colors.redAccent, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  utm == null
                      ? 'Posicione a mira sobre o mapa'
                      : 'Mira · E ${_nfArea.format(utm.easting)}  '
                          'N ${_nfArea.format(utm.northing)}  (${utm.zoneLabel})',
                  style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                      fontFeatures: [FontFeature.tabularFigures()]),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const Divider(color: Colors.white24, height: 14),
          // Área em destaque.
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _nfHa.format(m.hectares),
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    fontFeatures: [FontFeature.tabularFigures()]),
              ),
              const SizedBox(width: 4),
              const Padding(
                padding: EdgeInsets.only(bottom: 3),
                child: Text('ha',
                    style: TextStyle(color: Colors.white70, fontSize: 13)),
              ),
              const Spacer(),
              Text(
                '${_nfArea.format(m.areaSqMeters)} m²',
                style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    fontFeatures: [FontFeature.tabularFigures()]),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              _stat(Icons.timeline, 'Perímetro',
                  '${_nfM.format(m.perimeterMeters)} m'),
              const SizedBox(width: 18),
              _stat(Icons.scatter_plot, 'Vértices', '${m.vertexCount}'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stat(IconData icon, String label, String value) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: Colors.white54, size: 14),
        const SizedBox(width: 4),
        Text('$label: ',
            style: const TextStyle(color: Colors.white54, fontSize: 12)),
        Text(value,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()])),
      ],
    );
  }

  Widget _toolbar(bool hasVertices) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(0.2),
              blurRadius: 6,
              offset: const Offset(0, 2)),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: _primaryButton(
              icon: Icons.add_location_alt,
              label: 'Adicionar ponto',
              onTap: onAddPoint,
            ),
          ),
          const SizedBox(width: 4),
          _iconButton(
            icon: Icons.undo,
            tooltip: 'Desfazer último ponto',
            enabled: hasVertices,
            onTap: onUndo,
          ),
          _iconButton(
            icon: Icons.delete_outline,
            tooltip: 'Limpar medição',
            enabled: hasVertices,
            onTap: onClear,
            color: Colors.red[700],
          ),
        ],
      ),
    );
  }

  Widget _primaryButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return ElevatedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 20),
      label: Text(label,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
      style: ElevatedButton.styleFrom(
        backgroundColor: _green,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 12),
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  Widget _iconButton({
    required IconData icon,
    required String tooltip,
    required bool enabled,
    required VoidCallback onTap,
    Color? color,
  }) {
    return IconButton(
      onPressed: enabled ? onTap : null,
      icon: Icon(icon),
      color: color ?? Colors.black87,
      disabledColor: Colors.black26,
      tooltip: tooltip,
    );
  }
}
