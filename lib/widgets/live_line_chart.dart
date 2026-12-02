import 'package:flutter/material.dart';

/// One plotted line: a rolling buffer of values, a color, and a label.
class ChartSeries {
  ChartSeries({
    required this.label,
    required this.color,
    required this.values,
  });

  final String label;
  final Color color;
  final List<double> values;
}

/// A lightweight, dependency-free live line chart. Draws one or more
/// [ChartSeries] on a shared, auto-scaled Y axis (symmetric around
/// zero, since load-cell readings go negative/positive). Built with a
/// CustomPainter instead of a charting package so it has zero extra
/// dependencies.
class LiveLineChart extends StatelessWidget {
  const LiveLineChart({
    super.key,
    required this.series,
    this.height = 160,
    this.showLegend = true,
    this.unitLabel = 'kg',
  });

  final List<ChartSeries> series;
  final double height;
  final bool showLegend;
  final String unitLabel;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _LineChartPainter(series: series, unitLabel: unitLabel),
          ),
        ),
        if (showLegend && series.length > 1) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: series.map((s) {
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(color: s.color, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 6),
                  Text(s.label, style: const TextStyle(fontSize: 12)),
                ],
              );
            }).toList(),
          ),
        ],
      ],
    );
  }
}

class _LineChartPainter extends CustomPainter {
  _LineChartPainter({required this.series, required this.unitLabel});

  final List<ChartSeries> series;
  final String unitLabel;

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = const Color(0xFFF7F8FA);
    final rrect = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12));
    canvas.drawRRect(rrect, bgPaint);

    // Figure out a symmetric Y range from whatever data we have so
    // the zero line stays centered and the chart doesn't jump around
    // on every new sample.
    double maxAbs = 1.0;
    for (final s in series) {
      for (final v in s.values) {
        final a = v.abs();
        if (a > maxAbs) maxAbs = a;
      }
    }
    maxAbs *= 1.15; // headroom so peaks don't touch the edges

    final zeroY = size.height / 2;
    final gridPaint = Paint()
      ..color = Colors.black12
      ..strokeWidth = 1;

    // zero line
    canvas.drawLine(Offset(0, zeroY), Offset(size.width, zeroY), gridPaint);
    // quarter lines
    canvas.drawLine(Offset(0, zeroY / 2), Offset(size.width, zeroY / 2), gridPaint);
    canvas.drawLine(Offset(0, zeroY + zeroY / 2), Offset(size.width, zeroY + zeroY / 2), gridPaint);

    for (final s in series) {
      if (s.values.length < 2) continue;

      final path = Path();
      final n = s.values.length;
      final dx = size.width / (n - 1);

      for (int i = 0; i < n; i++) {
        final x = i * dx;
        final normalized = s.values[i] / maxAbs; // -1..1
        final y = zeroY - normalized * zeroY;

        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }

      final linePaint = Paint()
        ..color = s.color
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round;

      canvas.drawPath(path, linePaint);
    }

    // Y-axis max/min labels
    final textStyle = TextStyle(color: Colors.grey.shade600, fontSize: 10);
    _drawText(canvas, '+${maxAbs.toStringAsFixed(1)}$unitLabel', const Offset(4, 4), textStyle);
    _drawText(canvas, '-${maxAbs.toStringAsFixed(1)}$unitLabel', Offset(4, size.height - 16), textStyle);
  }

  void _drawText(Canvas canvas, String text, Offset offset, TextStyle style) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    );
    tp.layout();
    tp.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _LineChartPainter oldDelegate) => true;
}