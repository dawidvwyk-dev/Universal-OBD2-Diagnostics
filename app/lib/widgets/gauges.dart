import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Analog arc gauge.
class ArcGauge extends StatelessWidget {
  const ArcGauge({super.key, required this.value, required this.min, required this.max, required this.label, required this.unit});
  final double? value;
  final double min;
  final double max;
  final String label;
  final String unit;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _ArcPainter(value, min, max),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(label, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
              Text(unit, style: const TextStyle(color: AppColors.textSecondary)),
            ]),
          ),
        ),
      );
}

class _ArcPainter extends CustomPainter {
  _ArcPainter(this.value, this.min, this.max);
  final double? value;
  final double min, max;

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(size.width, size.height) / 2 - 10;
    final c = Offset(size.width / 2, size.height / 2 + 8);
    const start = math.pi * 0.75, sweep = math.pi * 1.5;
    final track = Paint()
      ..color = AppColors.outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(Rect.fromCircle(center: c, radius: r), start, sweep, false, track);
    final v = value;
    if (v == null || max <= min) return;
    final f = ((v - min) / (max - min)).clamp(0.0, 1.0);
    final color = f > 0.9 ? AppColors.critical : (f > 0.75 ? AppColors.warning : AppColors.accent);
    canvas.drawArc(Rect.fromCircle(center: c, radius: r), start, sweep * f, false, track..color = color);
  }

  @override
  bool shouldRepaint(_ArcPainter old) => old.value != value || old.min != min || old.max != max;
}

/// Small line chart of recent readings.
class Sparkline extends StatelessWidget {
  const Sparkline(this.values, {super.key, this.height = 40});
  final List<double> values;
  final double height;
  @override
  Widget build(BuildContext context) => SizedBox(height: height, child: CustomPaint(painter: _SparkPainter(List.of(values)), size: Size.infinite));
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.v);
  final List<double> v;
  @override
  void paint(Canvas canvas, Size size) {
    if (v.length < 2) return;
    final lo = v.reduce(math.min), hi = v.reduce(math.max);
    final span = hi - lo == 0 ? 1 : hi - lo;
    final path = Path();
    for (var i = 0; i < v.length; i++) {
      final x = i / (v.length - 1) * size.width;
      final y = size.height - (v[i] - lo) / span * (size.height - 4) - 2;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(path, Paint()
      ..color = AppColors.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5);
  }

  @override
  bool shouldRepaint(_SparkPainter old) => true;
}

/// A larger line chart with value labels and a time scale, for the Live Data
/// graph view. [values] are already in display units; [seconds] holds the
/// sample times in seconds relative to the newest sample (0 = now).
class TraceChart extends StatelessWidget {
  const TraceChart({super.key, required this.values, required this.seconds, required this.unit, this.height = 150});
  final List<double> values;
  final List<double> seconds;
  final String unit;
  final double height;
  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: CustomPaint(painter: _TracePainter(List.of(values), List.of(seconds), unit), size: Size.infinite),
      );
}

class _TracePainter extends CustomPainter {
  _TracePainter(this.v, this.t, this.unit);
  final List<double> v;
  final List<double> t;
  final String unit;

  void _label(Canvas c, String s, Offset at, {bool right = false}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: const TextStyle(color: AppColors.textSecondary, fontSize: 11)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, right ? at - Offset(tp.width, 0) : at);
  }

  @override
  void paint(Canvas canvas, Size size) {
    const left = 52.0, bottom = 18.0;
    final w = size.width - left, h = size.height - bottom;
    final grid = Paint()
      ..color = AppColors.outline
      ..strokeWidth = 1;
    for (var i = 0; i <= 2; i++) {
      final y = h * i / 2;
      canvas.drawLine(Offset(left, y), Offset(size.width, y), grid);
    }
    if (v.length < 2 || t.length != v.length) {
      _label(canvas, 'Waiting for data', Offset(left + 8, h / 2 - 7));
      return;
    }
    var lo = v.reduce(math.min), hi = v.reduce(math.max);
    if (hi - lo < 1e-9) {
      lo -= 1;
      hi += 1;
    }
    final span = t.first.abs() < 1e-9 ? 1.0 : t.first.abs();
    String fmt(double x) => x.abs() >= 100 ? x.toStringAsFixed(0) : x.toStringAsFixed(x.abs() >= 10 ? 1 : 2);
    _label(canvas, fmt(hi), const Offset(left - 4, 0), right: true);
    _label(canvas, fmt((hi + lo) / 2), Offset(left - 4, h / 2 - 7), right: true);
    _label(canvas, fmt(lo), Offset(left - 4, h - 14), right: true);
    _label(canvas, '-${span.toStringAsFixed(0)} s', Offset(left, h + 3));
    _label(canvas, 'now', Offset(size.width, h + 3), right: true);
    final path = Path();
    for (var i = 0; i < v.length; i++) {
      final x = left + (1 - t[i].abs() / span) * w;
      final y = h - (v[i] - lo) / (hi - lo) * (h - 4) - 2;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = AppColors.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_TracePainter old) => true;
}
