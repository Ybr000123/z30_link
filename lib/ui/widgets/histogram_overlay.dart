import 'dart:typed_data';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// Normalized 64-bin RGB + Luminance histogram computed from RGBA image bytes.
class HistogramData {
  static const int binCount = 64;

  final List<double> r;
  final List<double> g;
  final List<double> b;
  final List<double> luma;

  const HistogramData({
    required this.r,
    required this.g,
    required this.b,
    required this.luma,
  });

  factory HistogramData.empty() => HistogramData(
        r: List<double>.filled(binCount, 0),
        g: List<double>.filled(binCount, 0),
        b: List<double>.filled(binCount, 0),
        luma: List<double>.filled(binCount, 0),
      );
}

/// Fast sampled histogram calculation from raw RGBA8888 pixels.
HistogramData computeHistogramFromRgba(
  Uint8List rgba,
  int width,
  int height, {
  int stride = 4,
}) {
  if (rgba.length < 4 || width <= 0 || height <= 0) {
    return HistogramData.empty();
  }
  final bins = HistogramData.binCount;
  final rHist = List<int>.filled(bins, 0);
  final gHist = List<int>.filled(bins, 0);
  final bHist = List<int>.filled(bins, 0);
  final lHist = List<int>.filled(bins, 0);

  final safeStride = stride < 1 ? 1 : stride;
  for (var y = 0; y < height; y += safeStride) {
    final rowOffset = y * width * 4;
    for (var x = 0; x < width; x += safeStride) {
      final idx = rowOffset + x * 4;
      if (idx + 2 >= rgba.length) break;
      final r = rgba[idx];
      final g = rgba[idx + 1];
      final b = rgba[idx + 2];
      final l = (0.299 * r + 0.587 * g + 0.114 * b).round().clamp(0, 255);

      rHist[r >> 2]++;
      gHist[g >> 2]++;
      bHist[b >> 2]++;
      lHist[l >> 2]++;
    }
  }

  var maxCount = 1;
  for (var i = 0; i < bins; i++) {
    if (lHist[i] > maxCount) maxCount = lHist[i];
    if (rHist[i] > maxCount) maxCount = rHist[i];
    if (gHist[i] > maxCount) maxCount = gHist[i];
    if (bHist[i] > maxCount) maxCount = bHist[i];
  }

  final normR = List<double>.generate(bins, (i) => rHist[i] / maxCount);
  final normG = List<double>.generate(bins, (i) => gHist[i] / maxCount);
  final normB = List<double>.generate(bins, (i) => bHist[i] / maxCount);
  final normL = List<double>.generate(bins, (i) => lHist[i] / maxCount);

  return HistogramData(r: normR, g: normG, b: normB, luma: normL);
}

/// Compact iOS frosted-glass live RGB + Luminance histogram widget.
class HistogramOverlay extends StatelessWidget {
  final HistogramData? data;
  final double width;
  final double height;

  const HistogramOverlay({
    super.key,
    required this.data,
    this.width = 132,
    this.height = 56,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          width: width,
          height: height,
          padding: const EdgeInsets.fromLTRB(5, 6, 5, 4),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.52),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.18),
              width: 0.8,
            ),
          ),
          child: CustomPaint(
            painter: _HistogramPainter(data ?? HistogramData.empty()),
          ),
        ),
      ),
    );
  }
}

class _HistogramPainter extends CustomPainter {
  final HistogramData data;

  const _HistogramPainter(this.data);

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.14)
      ..strokeWidth = 0.6;
    for (var i = 1; i <= 3; i++) {
      final dx = size.width * i / 4;
      canvas.drawLine(Offset(dx, 0), Offset(dx, size.height), gridPaint);
    }

    _drawChannel(canvas, size, data.r, const Color(0x88FF453A));
    _drawChannel(canvas, size, data.g, const Color(0x8832D74B));
    _drawChannel(canvas, size, data.b, const Color(0x880A84FF));
    _drawLumaCurve(canvas, size, data.luma, Colors.white.withValues(alpha: 0.90));
  }

  void _drawChannel(Canvas canvas, Size size, List<double> values, Color color) {
    final n = values.length;
    if (n < 2) return;
    final path = Path()..moveTo(0, size.height);
    for (var i = 0; i < n; i++) {
      final x = size.width * i / (n - 1);
      final y = size.height * (1.0 - values[i].clamp(0.0, 1.0));
      path.lineTo(x, y);
    }
    path
      ..lineTo(size.width, size.height)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
  }

  void _drawLumaCurve(Canvas canvas, Size size, List<double> values, Color color) {
    final n = values.length;
    if (n < 2) return;
    final path = Path();
    for (var i = 0; i < n; i++) {
      final x = size.width * i / (n - 1);
      final y = size.height * (1.0 - values[i].clamp(0.0, 1.0));
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _HistogramPainter oldDelegate) =>
      oldDelegate.data != data;
}
