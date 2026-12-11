import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// 一条数据序列。
class ChartSeries {
  const ChartSeries(
    this.label,
    this.color,
    this.values, {
    this.bar = false,
    this.dashed = false,
    this.rightAxis = false,
  });

  final String label;
  final Color color;
  final List<double?> values;

  /// 柱子（多个柱序列会堆叠）。
  final bool bar;
  final bool dashed;

  /// 用右侧坐标轴（0–1 的比例）。
  final bool rightAxis;
}

/// 简单的折线/堆叠柱状图（不依赖第三方图表库）。
class SimpleChart extends StatelessWidget {
  const SimpleChart({
    super.key,
    required this.xLabels,
    required this.series,
    this.yMax,
    this.yMin = 0,
    this.height = 220,
    this.yUnit = '',
    this.rightMax = 1,
    this.hLine,
    this.hLineColor,
  });

  final List<String> xLabels;
  final List<ChartSeries> series;
  final double? yMax;
  final double yMin;
  final double height;
  final String yUnit;
  final double rightMax;

  /// 右轴上的一条参考线（例如副业占比上限）。
  final double? hLine;
  final Color? hLineColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _ChartPainter(
              xLabels: xLabels,
              series: series,
              yMax: yMax,
              yMin: yMin,
              yUnit: yUnit,
              rightMax: rightMax,
              hLine: hLine,
              hLineColor: hLineColor ?? theme.colorScheme.error,
              grid: theme.colorScheme.outlineVariant,
              text: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 14,
          runSpacing: 4,
          children: [
            for (final s in series)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 14, height: s.bar ? 10 : 3, color: s.color),
                  const SizedBox(width: 4),
                  Text(s.label, style: const TextStyle(fontSize: 12)),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.xLabels,
    required this.series,
    required this.yMax,
    required this.yMin,
    required this.yUnit,
    required this.rightMax,
    required this.hLine,
    required this.hLineColor,
    required this.grid,
    required this.text,
  });

  final List<String> xLabels;
  final List<ChartSeries> series;
  final double? yMax;
  final double yMin;
  final String yUnit;
  final double rightMax;
  final double? hLine;
  final Color hLineColor;
  final Color grid;
  final Color text;

  void _text(Canvas c, String s, Offset at, {TextAlign align = TextAlign.left, double size = 10}) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(color: text, fontSize: size),
      ),
      textDirection: TextDirection.ltr,
      textAlign: align,
    )..layout();
    var dx = at.dx;
    if (align == TextAlign.center) dx -= tp.width / 2;
    if (align == TextAlign.right) dx -= tp.width;
    tp.paint(c, Offset(dx, at.dy - tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final n = xLabels.length;
    if (n == 0) return;
    final hasRight = series.any((s) => s.rightAxis);
    const left = 34.0, bottom = 20.0, top = 6.0;
    final right = hasRight ? 34.0 : 8.0;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    if (w <= 0 || h <= 0) return;

    // 纵轴范围：柱子按堆叠后的总高
    var maxV = yMax ?? 0;
    if (yMax == null) {
      for (var i = 0; i < n; i++) {
        var stack = 0.0;
        for (final s in series.where((s) => s.bar && !s.rightAxis)) {
          stack += (i < s.values.length ? s.values[i] : null) ?? 0;
        }
        maxV = math.max(maxV, stack);
        for (final s in series.where((s) => !s.bar && !s.rightAxis)) {
          final v = i < s.values.length ? s.values[i] : null;
          if (v != null) maxV = math.max(maxV, v);
        }
      }
      maxV = maxV <= 0 ? 1 : (maxV * 1.1);
    }
    double y(double v) => top + h - (v - yMin) / (maxV - yMin) * h;
    double yr(double v) => top + h - v / rightMax * h;
    final step = w / n;
    double x(int i) => left + step * (i + 0.5);

    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 0.6;
    for (var k = 0; k <= 4; k++) {
      final v = yMin + (maxV - yMin) * k / 4;
      final yy = y(v);
      canvas.drawLine(Offset(left, yy), Offset(left + w, yy), gridPaint);
      _text(
        canvas,
        v >= 10 || v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1),
        Offset(left - 4, yy),
        align: TextAlign.right,
      );
      if (hasRight) _text(canvas, '${(rightMax * k / 4 * 100).round()}%', Offset(left + w + 4, yr(rightMax * k / 4)));
    }
    if (yUnit.isNotEmpty) _text(canvas, yUnit, Offset(2, top + 2));

    // 横轴标签：最多 8 个
    final every = math.max(1, (n / 8).ceil());
    for (var i = 0; i < n; i += every) {
      _text(canvas, xLabels[i], Offset(x(i), size.height - bottom / 2 + 2), align: TextAlign.center);
    }

    // 堆叠柱
    final bars = series.where((s) => s.bar).toList();
    if (bars.isNotEmpty) {
      final bw = math.max(1.5, step * 0.7);
      for (var i = 0; i < n; i++) {
        var base = 0.0;
        for (final s in bars) {
          final v = (i < s.values.length ? s.values[i] : null) ?? 0;
          if (v <= 0) continue;
          final r = Rect.fromLTRB(x(i) - bw / 2, y(base + v), x(i) + bw / 2, y(base));
          canvas.drawRect(r, Paint()..color = s.color);
          base += v;
        }
      }
    }

    // 折线
    for (final s in series.where((s) => !s.bar)) {
      final p = Paint()
        ..color = s.color
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke;
      Path? path;
      for (var i = 0; i < n && i < s.values.length; i++) {
        final v = s.values[i];
        if (v == null) {
          path = null;
          continue;
        }
        final pt = Offset(x(i), s.rightAxis ? yr(v) : y(v));
        if (path == null) {
          path = Path()..moveTo(pt.dx, pt.dy);
          canvas.drawCircle(pt, 1.6, Paint()..color = s.color);
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
        canvas.drawPath(path, p);
      }
    }

    if (hLine != null && hasRight) {
      final yy = yr(hLine!);
      final p = Paint()
        ..color = hLineColor
        ..strokeWidth = 1;
      for (var xx = left; xx < left + w; xx += 8) {
        canvas.drawLine(Offset(xx, yy), Offset(math.min(xx + 4, left + w), yy), p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) => true;
}

/// 7 日滑动平均（窗口里至少有一个值）。
List<double?> rollingMean(List<double?> xs, [int window = 7]) {
  final out = <double?>[];
  for (var i = 0; i < xs.length; i++) {
    final w = xs.sublist(math.max(0, i - window + 1), i + 1).whereType<double>().toList();
    out.add(w.isEmpty ? null : w.reduce((a, b) => a + b) / w.length);
  }
  return out;
}
