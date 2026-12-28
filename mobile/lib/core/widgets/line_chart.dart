import '../i18n/language.dart';
import '../utils/format.dart';
import 'app_card.dart';
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

class LineSeries {
  const LineSeries({
    required this.name,
    required this.values,
    required this.color,
    this.dashed = false,
    this.fill = false,
    this.bars = false,
  });

  final String name;
  final List<double?> values;
  final Color color;
  final bool dashed;
  final bool fill;
  final bool bars;
}

class HourlyLineChart extends StatelessWidget {
  const HourlyLineChart({
    super.key,
    required this.series,
    this.height = 160,
    this.percent = false,
  });

  final List<LineSeries> series;
  final double height;
  final bool percent;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final small = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: c.muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 14,
          runSpacing: 4,
          children: [
            for (final s in series)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 16, height: 3, color: s.color),
                  const SizedBox(width: 6),
                  Flexible(child: Text(s.name, style: small)),
                ],
              ),
          ],
        ),
        const SizedBox(height: 8),
        Semantics(
          image: true,
          label: series
              .where((s) => s.values.whereType<double>().isNotEmpty)
              .map((s) {
                final points = s.values.whereType<double>().toList()..sort();
                final range = points.first == points.last
                    ? fmt1(points.first)
                    : tr(
                        'от ${fmt1(points.first)} до ${fmt1(points.last)}',
                        'from ${fmt1(points.first)} to ${fmt1(points.last)}',
                      );
                return '${s.name} $range';
              })
              .join('. '),
          child: SizedBox(
            height: height,
            width: double.infinity,
            child: CustomPaint(
              painter: _LinePainter(
                percent: percent,
                series: series,
                grid: c.line,
                label: c.faint,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.percent,
    required this.series,
    required this.grid,
    required this.label,
  });

  final List<LineSeries> series;
  final bool percent;
  final Color grid;
  final Color label;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 42.0;
    const bottom = 23.0;
    final w = size.width - left - 10;
    final h = size.height - bottom;

    var peak = 1.0;
    var count = 24;
    for (final s in series) {
      if (s.values.length > count) count = s.values.length;
      for (final v in s.values) {
        if (v != null && v.abs() > peak) peak = v.abs();
      }
    }
    final top = percent ? 100.0 : _niceTop(peak);
    final low = series.any((s) => s.bars) ? -top : 0.0;
    double yFor(double v) => h * (top - v.clamp(low, top)) / (top - low);

    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = h - h * i / 4;
      canvas.drawLine(Offset(left, y), Offset(left + w, y), gridPaint);
      _text(
        canvas,
        (low + (top - low) * i / 4).round().toString(),
        Offset(0, y - 7),
        label,
        align: TextAlign.right,
        width: left - 6,
      );
    }
    for (final t in [0, 6, 12, 18, 24]) {
      final x = left + w * t / count;
      _text(
        canvas,
        t.toString().padLeft(2, '0'),
        Offset(x - 11, h + 3),
        label,
        width: 22,
        align: TextAlign.center,
      );
    }

    for (final s in series) {
      final paint = Paint()
        ..color = s.color
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round;
      var path = Path();
      var open = false;
      for (var i = 0; i < s.values.length; i++) {
        final v = s.values[i];
        if (v == null) {
          open = false;
          continue;
        }
        // точка в середине часа
        final x = left + w * (i + 0.5) / count;
        final y = yFor(v);
        if (s.bars) {
          if (v != 0) {
            canvas.drawRect(
              Rect.fromLTRB(
                x - w / count * .34,
                v > 0 ? y : yFor(0),
                x + w / count * .34,
                v > 0 ? yFor(0) : y,
              ),
              Paint()..color = s.color,
            );
          }
          continue;
        }
        if (!open) {
          path.moveTo(x, y);
          open = true;
        } else {
          path.lineTo(x, y);
        }
      }
      if (s.fill && s.values.isNotEmpty && !s.values.contains(null)) {
        final area = Path.from(path)
          ..lineTo(left + w * (s.values.length - .5) / count, h)
          ..lineTo(left + w * .5 / count, h)
          ..close();
        canvas.drawPath(area, Paint()..color = s.color.withValues(alpha: .2));
      }
      if (s.dashed) {
        _dash(canvas, path, paint);
      } else {
        canvas.drawPath(path, paint);
      }
    }
  }

  double _niceTop(double peak) {
    for (final step in [4.0, 8, 20, 40, 80, 100, 120, 200, 400, 800, 1600]) {
      if (peak <= step) return step.toDouble();
    }
    return (peak / 100).ceil() * 100.0;
  }

  void _dash(Canvas canvas, Path path, Paint paint) {
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 5), paint);
        d += 9;
      }
    }
  }

  void _text(
    Canvas canvas,
    String text,
    Offset at,
    Color color, {
    double width = 30,
    TextAlign align = TextAlign.left,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: "IBM Plex Sans",
          fontSize: 13,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: align,
    )..layout(minWidth: width, maxWidth: width);
    painter.paint(canvas, at);
  }

  @override
  bool shouldRepaint(covariant _LinePainter old) =>
      old.percent != percent ||
      old.series != series ||
      old.grid != grid ||
      old.label != label;
}

class ChartCard extends StatelessWidget {
  const ChartCard({
    super.key,
    required this.title,
    required this.series,
    this.percent = false,
  });
  final String title;
  final List<LineSeries> series;
  final bool percent;
  @override
  Widget build(BuildContext context) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        HourlyLineChart(series: series, percent: percent, height: 185),
      ],
    ),
  );
}
