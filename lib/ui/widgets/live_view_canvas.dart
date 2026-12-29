import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'histogram_overlay.dart';

/// Renders Nikon Z30 LiveView JPEG frames using GPU fragment shader for
/// zero-lag Zebra stripes, Focus Peaking, and exact Cover/Contain scaling.
class LiveViewCanvas extends StatefulWidget {
  final Uint8List? jpegBytes;
  final bool coverMode;
  final bool showGrid;
  final bool showZebra;
  final double zebraThreshold;
  final bool showPeaking;
  final double peakingThreshold;
  final (double r, double g, double b) peakingColorRgb;
  final bool computeHistogram;
  final ValueChanged<HistogramData>? onHistogramUpdated;
  final void Function(int width, int height)? onImageSizeChanged;
  final void Function(double nx, double ny)? onTapFocusNormalized;

  const LiveViewCanvas({
    super.key,
    required this.jpegBytes,
    required this.coverMode,
    required this.showGrid,
    required this.showZebra,
    required this.zebraThreshold,
    required this.showPeaking,
    required this.peakingThreshold,
    required this.peakingColorRgb,
    required this.computeHistogram,
    this.onHistogramUpdated,
    this.onImageSizeChanged,
    this.onTapFocusNormalized,
  });

  @override
  State<LiveViewCanvas> createState() => _LiveViewCanvasState();
}

class _LiveViewCanvasState extends State<LiveViewCanvas>
    with SingleTickerProviderStateMixin {
  ui.FragmentShader? _shader;
  ui.Image? _currentImage;
  Uint8List? _lastBytes;
  bool _decoding = false;
  Uint8List? _pendingBytes;
  DateTime _lastHistAt = DateTime.fromMillisecondsSinceEpoch(0);
  double _elapsedSec = 0.0;
  Ticker? _zebraTicker;

  @override
  void initState() {
    super.initState();
    unawaited(_loadShader());
    _syncZebraTicker();
    if (widget.jpegBytes != null) {
      _enqueueDecode(widget.jpegBytes!);
    }
  }

  @override
  void didUpdateWidget(covariant LiveViewCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.showZebra != oldWidget.showZebra) {
      _syncZebraTicker();
    }
    if (widget.jpegBytes != null && !identical(widget.jpegBytes, _lastBytes)) {
      _enqueueDecode(widget.jpegBytes!);
    }
    if (widget.computeHistogram && !oldWidget.computeHistogram && _currentImage != null) {
      unawaited(_updateHistogram(_currentImage!, force: true));
    }
  }

  void _syncZebraTicker() {
    if (widget.showZebra) {
      _zebraTicker ??= createTicker((elapsed) {
        if (!mounted) return;
        setState(() {
          _elapsedSec = elapsed.inMilliseconds / 1000.0;
        });
      });
      if (!_zebraTicker!.isActive) {
        _zebraTicker!.start();
      }
    } else {
      _zebraTicker?.stop();
    }
  }

  Future<void> _loadShader() async {
    try {
      final program = await ui.FragmentProgram.fromAsset('shaders/monitor_assist.frag');
      if (!mounted) return;
      _shader = program.fragmentShader();
      setState(() {});
    } catch (_) {
      // Headless tests or fallback software renderers smoothly draw raw ui.Image
    }
  }

  void _enqueueDecode(Uint8List bytes) {
    _lastBytes = bytes;
    if (_decoding) {
      _pendingBytes = bytes;
      return;
    }
    _decoding = true;
    unawaited(_decodeLoop(bytes));
  }

  Future<void> _decodeLoop(Uint8List initial) async {
    Uint8List? current = initial;
    while (current != null && mounted) {
      try {
        final codec = await ui.instantiateImageCodec(current);
        final frame = await codec.getNextFrame();
        codec.dispose();

        if (!mounted) {
          frame.image.dispose();
          break;
        }

        final old = _currentImage;
        final newImg = frame.image;
        _currentImage = newImg;
        if (old == null || old.width != newImg.width || old.height != newImg.height) {
          widget.onImageSizeChanged?.call(newImg.width, newImg.height);
        }
        setState(() {});
        old?.dispose();

        if (widget.computeHistogram) {
          unawaited(_updateHistogram(frame.image));
        }
      } catch (_) {
        // Skip corrupted frame silently
      }

      current = _pendingBytes;
      _pendingBytes = null;
    }
    _decoding = false;
  }

  Future<void> _updateHistogram(ui.Image image, {bool force = false}) async {
    final now = DateTime.now();
    if (!force && now.difference(_lastHistAt).inMilliseconds < 350) return;
    _lastHistAt = now;
    try {
      final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (byteData == null || !mounted) return;
      final hist = computeHistogramFromRgba(
        byteData.buffer.asUint8List(),
        image.width,
        image.height,
        stride: 4,
      );
      widget.onHistogramUpdated?.call(hist);
    } catch (_) {}
  }

  /// Converts a tap position in widget coordinates to normalized [0..1]
  /// camera sensor coordinates accounting for cover/contain cropping.
  Offset? _mapTapToImageNormalized(Offset localPos, Size viewSize) {
    final img = _currentImage;
    if (img == null || viewSize.width <= 0 || viewSize.height <= 0) {
      return null;
    }
    final viewAspect = viewSize.width / viewSize.height;
    final imgAspect = img.width / img.height;
    var u = localPos.dx / viewSize.width;
    var v = localPos.dy / viewSize.height;

    if (widget.coverMode) {
      if (viewAspect > imgAspect) {
        final scale = imgAspect / viewAspect;
        v = (v - 0.5) * scale + 0.5;
      } else {
        final scale = viewAspect / imgAspect;
        u = (u - 0.5) * scale + 0.5;
      }
    } else {
      if (viewAspect > imgAspect) {
        final scale = viewAspect / imgAspect;
        u = (u - 0.5) * scale + 0.5;
      } else {
        final scale = imgAspect / viewAspect;
        v = (v - 0.5) * scale + 0.5;
      }
    }
    if (u < 0 || u > 1 || v < 0 || v > 1) return null;
    return Offset(u, v);
  }

  @override
  void dispose() {
    _zebraTicker?.dispose();
    _shader?.dispose();
    _currentImage?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              final norm = _mapTapToImageNormalized(details.localPosition, size);
              if (norm != null) {
                widget.onTapFocusNormalized?.call(norm.dx, norm.dy);
              }
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (_currentImage != null)
                  CustomPaint(
                    painter: _LiveViewPainter(
                      image: _currentImage!,
                      shader: _shader,
                      coverMode: widget.coverMode,
                      showZebra: widget.showZebra,
                      zebraThreshold: widget.zebraThreshold,
                      showPeaking: widget.showPeaking,
                      peakingThreshold: widget.peakingThreshold,
                      peakingColorRgb: widget.peakingColorRgb,
                      timeSec: _elapsedSec,
                    ),
                  ),
                if (widget.showGrid && _currentImage != null)
                  IgnorePointer(
                    child: CustomPaint(
                      painter: _GridPainter(
                        coverMode: widget.coverMode,
                        imageWidth: _currentImage!.width.toDouble(),
                        imageHeight: _currentImage!.height.toDouble(),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _LiveViewPainter extends CustomPainter {
  final ui.Image image;
  final ui.FragmentShader? shader;
  final bool coverMode;
  final bool showZebra;
  final double zebraThreshold;
  final bool showPeaking;
  final double peakingThreshold;
  final (double r, double g, double b) peakingColorRgb;
  final double timeSec;

  _LiveViewPainter({
    required this.image,
    required this.shader,
    required this.coverMode,
    required this.showZebra,
    required this.zebraThreshold,
    required this.showPeaking,
    required this.peakingThreshold,
    required this.peakingColorRgb,
    required this.timeSec,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final activeShader = shader;
    if (activeShader != null) {
      activeShader
        ..setFloat(0, size.width)
        ..setFloat(1, size.height)
        ..setFloat(2, image.width.toDouble())
        ..setFloat(3, image.height.toDouble())
        ..setFloat(4, coverMode ? 1.0 : 0.0)
        ..setFloat(5, showZebra ? 1.0 : 0.0)
        ..setFloat(6, zebraThreshold)
        ..setFloat(7, showPeaking ? 1.0 : 0.0)
        ..setFloat(8, peakingThreshold)
        ..setFloat(9, peakingColorRgb.$1)
        ..setFloat(10, peakingColorRgb.$2)
        ..setFloat(11, peakingColorRgb.$3)
        ..setFloat(12, timeSec)
        ..setImageSampler(0, image);

      canvas.drawRect(rect, Paint()..shader = activeShader);
      return;
    }

    // Fallback when shader is unavailable (e.g. unit tests)
    final fit = coverMode ? BoxFit.cover : BoxFit.contain;
    paintImage(
      canvas: canvas,
      rect: rect,
      image: image,
      fit: fit,
      filterQuality: FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(covariant _LiveViewPainter oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.shader != shader ||
      oldDelegate.coverMode != coverMode ||
      oldDelegate.showZebra != showZebra ||
      oldDelegate.zebraThreshold != zebraThreshold ||
      oldDelegate.showPeaking != showPeaking ||
      oldDelegate.peakingThreshold != peakingThreshold ||
      oldDelegate.peakingColorRgb != peakingColorRgb ||
      oldDelegate.timeSec != timeSec;
}

class _GridPainter extends CustomPainter {
  final bool coverMode;
  final double imageWidth;
  final double imageHeight;

  const _GridPainter({
    required this.coverMode,
    required this.imageWidth,
    required this.imageHeight,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final drawRect = _computeDrawRect(size);
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.30)
      ..strokeWidth = 0.8;
    for (var i = 1; i <= 2; i++) {
      final dx = drawRect.left + drawRect.width * i / 3;
      final dy = drawRect.top + drawRect.height * i / 3;
      canvas.drawLine(Offset(dx, drawRect.top), Offset(dx, drawRect.bottom), paint);
      canvas.drawLine(Offset(drawRect.left, dy), Offset(drawRect.right, dy), paint);
    }
  }

  Rect _computeDrawRect(Size size) {
    if (coverMode || imageWidth <= 0 || imageHeight <= 0) {
      return Offset.zero & size;
    }
    final viewAspect = size.width / size.height;
    final imgAspect = imageWidth / imageHeight;
    if (viewAspect > imgAspect) {
      final w = size.height * imgAspect;
      return Rect.fromLTWH((size.width - w) / 2, 0, w, size.height);
    } else {
      final h = size.width / imgAspect;
      return Rect.fromLTWH(0, (size.height - h) / 2, size.width, h);
    }
  }

  @override
  bool shouldRepaint(covariant _GridPainter oldDelegate) =>
      oldDelegate.coverMode != coverMode ||
      oldDelegate.imageWidth != imageWidth ||
      oldDelegate.imageHeight != imageHeight;
}
