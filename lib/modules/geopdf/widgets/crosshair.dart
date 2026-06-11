// lib/modules/geopdf/widgets/crosshair.dart
//
// Mira fixa no centro da tela (estilo Avenza Maps). NÃO se move com o mapa: o
// usuário arrasta o mapa por baixo da mira para posicionar o ponto de medição.
// Desenhada com CustomPainter (círculo + cruz) e envolta em IgnorePointer para
// não capturar os gestos do mapa.

import 'package:flutter/material.dart';

class Crosshair extends StatelessWidget {
  final Color color;
  final double size;

  const Crosshair({
    super.key,
    this.color = const Color(0xFFD32F2F),
    this.size = 44,
  });

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _CrosshairPainter(color)),
      ),
    );
  }
}

class _CrosshairPainter extends CustomPainter {
  final Color color;
  _CrosshairPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.28;

    // Contorno branco (legibilidade sobre qualquer fundo do mapa).
    final halo = Paint()
      ..color = Colors.white.withOpacity(0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;

    final gap = r + 3; // braços da cruz não tocam o círculo
    for (final p in <List<Offset>>[
      [Offset(c.dx, 0), Offset(c.dx, c.dy - gap)],
      [Offset(c.dx, c.dy + gap), Offset(c.dx, size.height)],
      [Offset(0, c.dy), Offset(c.dx - gap, c.dy)],
      [Offset(c.dx + gap, c.dy), Offset(size.width, c.dy)],
    ]) {
      canvas.drawLine(p[0], p[1], halo);
    }
    canvas.drawCircle(c, r, halo);

    for (final p in <List<Offset>>[
      [Offset(c.dx, 0), Offset(c.dx, c.dy - gap)],
      [Offset(c.dx, c.dy + gap), Offset(c.dx, size.height)],
      [Offset(0, c.dy), Offset(c.dx - gap, c.dy)],
      [Offset(c.dx + gap, c.dy), Offset(size.width, c.dy)],
    ]) {
      canvas.drawLine(p[0], p[1], pen);
    }
    canvas.drawCircle(c, r, pen);
    // Ponto central exato.
    canvas.drawCircle(c, 1.6, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _CrosshairPainter old) => old.color != color;
}
