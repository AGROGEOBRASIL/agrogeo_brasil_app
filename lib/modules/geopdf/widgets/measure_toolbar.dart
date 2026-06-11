// lib/modules/geopdf/widgets/measure_toolbar.dart
//
// UI do modo de medição de área (estilo Avenza), compacta e em dois estados,
// com transição suave (AnimatedSwitcher):
//
//  - VAZIO (0 vértices): coordenada da mira + hint + botão "Adicionar ponto".
//  - MEDINDO (1+ vértices): painel de resultado compacto (área em ha em
//    destaque; m²/perímetro/vértices numa linha menor; coordenada da mira numa
//    linha), barra (adicionar, desfazer, apagar) e, com 3+ vértices, "Salvar".
//
// Recebe os dados já calculados e dispara callbacks; a lógica fica na page.
// O respeito à barra de navegação do sistema (SafeArea) é feito pela page.

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/area_calculator.dart';
import '../services/coordinate_service.dart';

class MeasureToolbar extends StatelessWidget {
  static const Color _green = Color(0xFF388E3C);
  static const Color _blue = Color(0xFF1565C0);
  static final NumberFormat _nf = NumberFormat('#,##0.00', 'pt_BR');
  static final NumberFormat _nfHa = NumberFormat('#,##0.0000', 'pt_BR');
  static final NumberFormat _nfM = NumberFormat('#,##0.0', 'pt_BR');

  final AreaMeasurement measurement;
  final UtmCoordinate? crosshairUtm;

  final VoidCallback onAddPoint;
  final VoidCallback onUndo;
  final VoidCallback onClear;
  final VoidCallback onSave;

  const MeasureToolbar({
    super.key,
    required this.measurement,
    required this.crosshairUtm,
    required this.onAddPoint,
    required this.onUndo,
    required this.onClear,
    required this.onSave,
  });

  @override
  Widget build(BuildContext context) {
    final hasVertices = measurement.vertexCount > 0;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SizeTransition(
            sizeFactor: anim, axisAlignment: -1, child: child),
      ),
      child: hasVertices
          ? _measuringState(context)
          : _emptyState(context),
    );
  }

  // --- Estado VAZIO --------------------------------------------------------

  Widget _emptyState(BuildContext context) {
    return Column(
      key: const ValueKey('measure-empty'),
      mainAxisSize: MainAxisSize.min,
      children: [
        _darkPanel(
          child: Row(
            children: [
              const Icon(Icons.my_location, color: Colors.redAccent, size: 16),
              const SizedBox(width: 8),
              Expanded(child: _crosshairText(hint: true)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        _addPointButton(),
      ],
    );
  }

  // --- Estado MEDINDO ------------------------------------------------------

  Widget _measuringState(BuildContext context) {
    final m = measurement;
    final canSave = m.vertexCount >= 3;
    return Column(
      key: const ValueKey('measure-active'),
      mainAxisSize: MainAxisSize.min,
      children: [
        _darkPanel(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _crosshairText(hint: false),
              const Divider(color: Colors.white24, height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(_nfHa.format(m.hectares),
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          height: 1.0,
                          fontFeatures: [FontFeature.tabularFigures()])),
                  const SizedBox(width: 3),
                  const Padding(
                    padding: EdgeInsets.only(bottom: 2),
                    child: Text('ha',
                        style:
                            TextStyle(color: Colors.white70, fontSize: 13)),
                  ),
                  const Spacer(),
                  Flexible(
                    child: Text(
                      '${_nf.format(m.areaSqMeters)} m²  ·  '
                      '${_nfM.format(m.perimeterMeters)} m  ·  '
                      '${m.vertexCount} vért.',
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 11,
                          fontFeatures: [FontFeature.tabularFigures()]),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        _toolbar(canSave),
      ],
    );
  }

  Widget _toolbar(bool canSave) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: _barDecoration(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(child: _addPointButton(compact: true)),
              const SizedBox(width: 2),
              _iconButton(Icons.undo, 'Desfazer último ponto', onUndo),
              _iconButton(Icons.delete_outline, 'Apagar medição', onClear,
                  color: Colors.red[700]),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            child: canSave
                ? Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: onSave,
                        icon: const Icon(Icons.save_alt, size: 20),
                        label: const Text('Salvar medição',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 14)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _blue,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  // --- Peças ---------------------------------------------------------------

  Widget _crosshairText({required bool hint}) {
    final utm = crosshairUtm;
    if (utm == null) {
      return Text(
        hint ? 'Posicione a mira e toque em Adicionar ponto' : 'Mira sem posição',
        style: const TextStyle(color: Colors.white70, fontSize: 12),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Mira · E ${_nf.format(utm.easting)}  '
          'N ${_nf.format(utm.northing)}  (${utm.zoneLabel})',
          style: const TextStyle(
              color: Colors.white,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()]),
          overflow: TextOverflow.ellipsis,
        ),
        if (hint)
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Text('Posicione a mira e toque em Adicionar ponto',
                style: TextStyle(color: Colors.white54, fontSize: 11)),
          ),
      ],
    );
  }

  Widget _addPointButton({bool compact = false}) {
    return ElevatedButton.icon(
      onPressed: onAddPoint,
      icon: const Icon(Icons.add_location_alt, size: 20),
      label: const Text('Adicionar ponto',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
      style: ElevatedButton.styleFrom(
        backgroundColor: _green,
        foregroundColor: Colors.white,
        minimumSize: compact ? null : const Size.fromHeight(48),
        padding: const EdgeInsets.symmetric(vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  Widget _iconButton(IconData icon, String tooltip, VoidCallback onTap,
      {Color? color}) {
    return IconButton(
      onPressed: onTap,
      icon: Icon(icon),
      color: color ?? Colors.black87,
      tooltip: tooltip,
    );
  }

  Widget _darkPanel({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.78),
        borderRadius: BorderRadius.circular(12),
      ),
      child: child,
    );
  }

  BoxDecoration _barDecoration() => BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(0.2),
              blurRadius: 6,
              offset: const Offset(0, 2)),
        ],
      );
}
