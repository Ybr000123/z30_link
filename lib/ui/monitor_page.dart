import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/app_settings.dart';
import '../models/camera_models.dart';
import '../ptpip/nikon_z30_controller.dart';
import 'ios_theme.dart';
import 'widgets/histogram_overlay.dart';
import 'widgets/live_view_canvas.dart';

class MonitorPage extends StatefulWidget {
  final NikonZ30Controller controller;
  final AppSettings settings;
  final bool isFullscreen;
  final ValueChanged<bool> onFullscreenChanged;

  const MonitorPage({
    super.key,
    required this.controller,
    required this.settings,
    required this.isFullscreen,
    required this.onFullscreenChanged,
  });

  @override
  State<MonitorPage> createState() => _MonitorPageState();
}

class _MonitorPageState extends State<MonitorPage> {
  Offset? _focusBoxNormalized;
  Timer? _focusHideTimer;
  HistogramData? _histogramData;
  bool _landscapeHudVisible = true;
  bool _lockedLandscape = false;

  @override
  void dispose() {
    _focusHideTimer?.cancel();
    if (_lockedLandscape) {
      unawaited(
        SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.portraitUp,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]),
      );
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
    super.dispose();
  }

  Future<void> _toggleLandscapeFullscreen(bool enter) async {
    if (enter) {
      _lockedLandscape = true;
      _landscapeHudVisible = true;
      widget.onFullscreenChanged(true);
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      _lockedLandscape = false;
      widget.onFullscreenChanged(false);
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  void _showFocusIndicator(Offset norm) {
    _focusHideTimer?.cancel();
    setState(() {
      _focusBoxNormalized = norm;
    });
    _focusHideTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) {
        setState(() {
          _focusBoxNormalized = null;
        });
      }
    });
  }

  String _formatDuration(Duration d) {
    final mm = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final ss = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  Future<void> _showParamPicker(CameraParamInfo param) async {
    final brightness = Theme.of(context).brightness;
    final accent = IosPalette.accent(brightness);
    if (!param.writable) {
      _toast('${param.name} 在当前拍摄模式下为只读');
      return;
    }
    if (param.options.isEmpty) {
      _toast('相机未返回 ${param.name} 的可选列表');
      return;
    }

    final selected = await showModalBottomSheet<Object>(
      context: context,
      backgroundColor: IosPalette.cardBackground(brightness),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: IosPalette.separator(brightness),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
                child: Row(
                  children: [
                    Text(
                      '调整 ${param.name}',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: IosPalette.label(brightness),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '当前: ${param.displayValue}',
                      style: TextStyle(color: accent, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: IosPalette.separator(brightness).withValues(alpha: 0.5)),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: param.options.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 0.5,
                    indent: 18,
                    color: IosPalette.separator(brightness).withValues(alpha: 0.35),
                  ),
                  itemBuilder: (_, idx) {
                    final opt = param.options[idx];
                    final isCurrent = opt.value == param.currentValue;
                    return ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                      title: Text(
                        opt.label,
                        style: TextStyle(
                          color: isCurrent ? accent : IosPalette.label(brightness),
                          fontWeight: isCurrent ? FontWeight.w600 : FontWeight.normal,
                          fontSize: 15,
                        ),
                      ),
                      trailing: isCurrent
                          ? Icon(CupertinoIcons.checkmark_alt, color: accent, size: 20)
                          : null,
                      onTap: () => Navigator.of(ctx).pop(opt.value),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );

    if (selected != null) {
      await widget.controller.setParameter(param, selected);
    }
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.controller, widget.settings]),
      builder: (context, _) {
        final ctrl = widget.controller;
        final settings = widget.settings;
        return OrientationBuilder(
          builder: (context, orientation) {
            final isLandscape = orientation == Orientation.landscape || widget.isFullscreen;
            if (isLandscape) {
              return _buildLandscapeFullscreen(ctrl, settings);
            }
            return _buildPortraitLayout(ctrl, settings);
          },
        );
      },
    );
  }

  Widget _buildStatusDot(ConnectionPhase phase) {
    final color = switch (phase) {
      ConnectionPhase.connected => IosPalette.iosGreen,
      ConnectionPhase.connecting || ConnectionPhase.reconnecting => IosPalette.nikonYellow,
      ConnectionPhase.error => IosPalette.iosRed,
      ConnectionPhase.disconnected => const Color(0xFF8E8E93),
    };
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }

  Widget _buildLiveViewContent(
    NikonZ30Controller ctrl,
    AppSettings settings, {
    required bool coverMode,
  }) {
    return ValueListenableBuilder<Uint8List?>(
      valueListenable: ctrl.liveViewFrameNotifier,
      builder: (context, frame, _) {
        return Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Colors.black),
            if (frame != null)
              LiveViewCanvas(
                jpegBytes: frame,
                coverMode: coverMode,
                showGrid: settings.showGrid,
                showZebra: settings.showZebra,
                zebraThreshold: settings.zebraThreshold,
                showPeaking: settings.showPeaking,
                peakingThreshold: settings.peakingThreshold,
                peakingColorRgb: settings.peakingColor.rgb,
                computeHistogram: settings.showHistogram,
                onImageSizeChanged: ctrl.updateDecodedLiveViewSize,
                onHistogramUpdated: (hist) {
                  if (mounted) {
                    setState(() => _histogramData = hist);
                  }
                },
                onTapFocusNormalized: (nx, ny) {
                  if (!ctrl.isConnected) return;
                  _showFocusIndicator(Offset(nx, ny));
                  unawaited(ctrl.focusAtNormalized(nx, ny));
                },
              )
            else
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        ctrl.isConnected ? CupertinoIcons.video_camera : CupertinoIcons.wifi_slash,
                        size: 42,
                        color: Colors.white38,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        ctrl.isConnected
                            ? (ctrl.liveViewEnabled ? '等待实时取景画面...' : '实时取景已暂停')
                            : '连上 Z30 热点后点击右上角「连接」',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white60, fontSize: 13.5),
                      ),
                      if (ctrl.errorMessage != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          ctrl.errorMessage!,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: IosPalette.iosRed, fontSize: 11.5),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            if (_focusBoxNormalized != null)
              IgnorePointer(
                child: Align(
                  alignment: Alignment(
                    _focusBoxNormalized!.dx * 2 - 1,
                    _focusBoxNormalized!.dy * 2 - 1,
                  ),
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      border: Border.all(color: IosPalette.nikonYellow, width: 2),
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                ),
              ),
            if (ctrl.isRecording)
              IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: IosPalette.iosRed, width: 3.5),
                  ),
                ),
              ),
            if (ctrl.isRecording)
              Positioned(
                top: 10,
                left: 10,
                child: IosGlassPill(
                  tintColor: IosPalette.iosRed.withValues(alpha: 0.85),
                  borderColor: Colors.white.withValues(alpha: 0.25),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(CupertinoIcons.circle_fill, color: Colors.white, size: 9),
                      const SizedBox(width: 5),
                      Text(
                        'REC ${_formatDuration(ctrl.recordingDuration)}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 11.5,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  String _liveViewStatusSubtitle(NikonZ30Controller ctrl) {
    final parts = <String>[];
    if (ctrl.liveViewWidth > 0 && ctrl.liveViewHeight > 0) {
      parts.add('${ctrl.liveViewWidth}×${ctrl.liveViewHeight}');
    }
    if (ctrl.liveViewFps > 0) {
      parts.add('${ctrl.liveViewFps.toStringAsFixed(1)} FPS');
    }
    if (parts.isEmpty) {
      return '已连接';
    }
    return parts.join(' · ');
  }

  void _cycleLiveViewQuality(NikonZ30Controller ctrl, AppSettings settings) {
    final next = settings.liveViewQuality.next;
    settings.setLiveViewQuality(next);
    unawaited(ctrl.applyLiveViewQuality(next));
    _toast('取景画质已切换为「${next.label}」');
  }

  Widget _buildPortraitLayout(NikonZ30Controller ctrl, AppSettings settings) {
    final brightness = Theme.of(context).brightness;
    final accent = IosPalette.accent(brightness);
    final isConn = ctrl.isConnected;
    final isBusy = ctrl.phase == ConnectionPhase.connecting ||
        ctrl.phase == ConnectionPhase.reconnecting;
    final fillMode = settings.fillPortrait;

    final viewportContent = _buildLiveViewContent(ctrl, settings, coverMode: fillMode);

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          // Minimal iOS top status bar (camera IP intentionally hidden here)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 14, 10),
            decoration: BoxDecoration(
              color: IosPalette.headerBackground(brightness),
              border: Border(
                bottom: BorderSide(
                  color: IosPalette.separator(brightness).withValues(alpha: 0.45),
                  width: 0.5,
                ),
              ),
            ),
            child: Row(
              children: [
                _buildStatusDot(ctrl.phase),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isConn ? (ctrl.cameraName ?? 'Nikon Z30') : 'Z30 Link',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: IosPalette.label(brightness),
                        ),
                      ),
                      Text(
                        isConn
                            ? _liveViewStatusSubtitle(ctrl)
                            : ctrl.statusMessage,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: IosPalette.secondaryLabel(brightness),
                        ),
                      ),
                    ],
                  ),
                ),
                if (isConn && ctrl.batteryLevel != null)
                  Container(
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: IosPalette.secondaryFill(brightness),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          ctrl.batteryLevel! > 20
                              ? CupertinoIcons.battery_75_percent
                              : CupertinoIcons.battery_25_percent,
                          size: 14,
                          color: ctrl.batteryLevel! > 20
                              ? IosPalette.iosGreen
                              : IosPalette.iosRed,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          '${ctrl.batteryLevel}%',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: IosPalette.label(brightness),
                          ),
                        ),
                      ],
                    ),
                  ),
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  minimumSize: const Size(0, 32),
                  color: isConn ? IosPalette.secondaryFill(brightness) : accent,
                  borderRadius: BorderRadius.circular(18),
                  onPressed: isBusy
                      ? null
                      : () {
                          if (isConn) {
                            unawaited(ctrl.disconnect());
                          } else {
                            unawaited(ctrl.connect(host: settings.cameraHost));
                          }
                        },
                  child: Text(
                    isBusy ? '连接中' : (isConn ? '断开' : '连接'),
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: isConn ? IosPalette.label(brightness) : Colors.black,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Viewport area: 3:2 exact fit (zero black bars!) or full-bleed fill
          Expanded(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                fillMode ? 0 : 10,
                fillMode ? 0 : 10,
                fillMode ? 0 : 10,
                fillMode ? 0 : 6,
              ),
              child: Center(
                child: Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(fillMode ? 0 : 16),
                      child: fillMode
                          ? SizedBox.expand(child: viewportContent)
                          : AspectRatio(
                              aspectRatio: 3 / 2,
                              child: viewportContent,
                            ),
                    ),
                    if (settings.showHistogram && ctrl.currentFrame != null)
                      Positioned(
                        left: 10,
                        bottom: 10,
                        child: HistogramOverlay(data: _histogramData),
                      ),
                    Positioned(
                      top: 10,
                      right: 10,
                      child: GestureDetector(
                        onTap: () => unawaited(_toggleLandscapeFullscreen(true)),
                        child: const IosGlassPill(
                          padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(CupertinoIcons.fullscreen, color: Colors.white, size: 14),
                              SizedBox(width: 4),
                              Text(
                                '横屏全屏',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Assist tools bar
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              children: [
                _ToolChip(
                  icon: CupertinoIcons.gauge,
                  label: settings.liveViewQuality.label,
                  active: settings.liveViewQuality == LiveViewQualityChoice.high,
                  onTap: () => _cycleLiveViewQuality(ctrl, settings),
                ),
                const SizedBox(width: 8),
                _ToolChip(
                  icon: CupertinoIcons.chart_bar_alt_fill,
                  label: '直方图',
                  active: settings.showHistogram,
                  onTap: () => settings.setShowHistogram(!settings.showHistogram),
                ),
                const SizedBox(width: 8),
                _ToolChip(
                  icon: CupertinoIcons.sun_max_fill,
                  label: '斑马纹',
                  active: settings.showZebra,
                  onTap: () => settings.setShowZebra(!settings.showZebra),
                ),
                const SizedBox(width: 8),
                _ToolChip(
                  icon: CupertinoIcons.sparkles,
                  label: '峰值',
                  active: settings.showPeaking,
                  activeColor: settings.peakingColor.color,
                  onTap: () => settings.setShowPeaking(!settings.showPeaking),
                ),
                const SizedBox(width: 8),
                _ToolChip(
                  icon: CupertinoIcons.grid,
                  label: '网格',
                  active: settings.showGrid,
                  onTap: () => settings.setShowGrid(!settings.showGrid),
                ),
                const SizedBox(width: 8),
                _ToolChip(
                  icon: fillMode
                      ? CupertinoIcons.arrow_down_right_arrow_up_left
                      : CupertinoIcons.arrow_up_left_arrow_down_right,
                  label: fillMode ? '铺满' : '3:2',
                  active: fillMode,
                  onTap: () => settings.setFillPortrait(!fillMode),
                ),
                if (isConn) ...[
                  const SizedBox(width: 8),
                  _ToolChip(
                    icon: CupertinoIcons.refresh,
                    label: '刷参数',
                    active: false,
                    onTap: () => unawaited(ctrl.refreshParameters()),
                  ),
                ],
              ],
            ),
          ),

          // Exposure parameters strip
          _buildParamsStrip(ctrl, brightness, overlay: false),

          // Shutter / Video / AF control deck
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            decoration: BoxDecoration(
              color: IosPalette.cardBackground(brightness),
              border: Border(
                top: BorderSide(
                  color: IosPalette.separator(brightness).withValues(alpha: 0.45),
                  width: 0.5,
                ),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _DeckIconButton(
                  icon: ctrl.liveViewEnabled ? CupertinoIcons.eye_fill : CupertinoIcons.eye_slash,
                  label: ctrl.liveViewEnabled ? '取景开' : '取景关',
                  active: ctrl.liveViewEnabled,
                  onTap: isConn
                      ? () {
                          if (ctrl.liveViewEnabled) {
                            unawaited(ctrl.stopLiveView());
                          } else {
                            unawaited(ctrl.startLiveView());
                          }
                        }
                      : null,
                ),
                _DeckIconButton(
                  icon: CupertinoIcons.viewfinder,
                  label: '对焦',
                  onTap: isConn ? () => unawaited(ctrl.triggerAutofocus()) : null,
                ),
                _ShutterButton(
                  enabled: isConn,
                  brightness: brightness,
                  onTap: () => unawaited(ctrl.capturePhoto()),
                ),
                _RecordButton(
                  enabled: isConn,
                  recording: ctrl.isRecording,
                  labelColor: IosPalette.secondaryLabel(brightness),
                  onTap: () => unawaited(ctrl.toggleMovieRecording()),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLandscapeFullscreen(NikonZ30Controller ctrl, AppSettings settings) {
    final isConn = ctrl.isConnected;
    final fillMode = settings.fillLandscape;

    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 100% edge-to-edge monitor canvas
          Positioned.fill(
            child: _buildLiveViewContent(ctrl, settings, coverMode: fillMode),
          ),

          // Live histogram overlay
          if (settings.showHistogram && ctrl.currentFrame != null)
            Positioned(
              left: 20,
              top: _landscapeHudVisible ? 64 : 16,
              child: SafeArea(
                right: false,
                bottom: false,
                child: HistogramOverlay(
                  data: _histogramData,
                  width: 148,
                  height: 62,
                ),
              ),
            ),

          // Minimal corner toggle when HUD is hidden
          if (!_landscapeHudVisible)
            Positioned(
              top: 14,
              right: 18,
              child: SafeArea(
                child: GestureDetector(
                  onTap: () => setState(() => _landscapeHudVisible = true),
                  child: const IosGlassPill(
                    child: Icon(CupertinoIcons.eye, color: Colors.white, size: 18),
                  ),
                ),
              ),
            ),

          if (_landscapeHudVisible) ...[
            // Top frosted toolbar
            Positioned(
              top: 10,
              left: 14,
              right: 14,
              child: SafeArea(
                bottom: false,
                child: Row(
                  children: [
                    IosGlassPill(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildStatusDot(ctrl.phase),
                          const SizedBox(width: 6),
                          Text(
                            isConn
                                ? '${ctrl.cameraName ?? 'Z30'} · ${_liveViewStatusSubtitle(ctrl)}${ctrl.batteryLevel != null ? ' · ${ctrl.batteryLevel}%' : ''}'
                                : '未连接',
                            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _GlassToolToggle(
                              label: settings.liveViewQuality.label,
                              active: settings.liveViewQuality == LiveViewQualityChoice.high,
                              onTap: () => _cycleLiveViewQuality(ctrl, settings),
                            ),
                            const SizedBox(width: 6),
                            _GlassToolToggle(
                              label: '直方图',
                              active: settings.showHistogram,
                              onTap: () => settings.setShowHistogram(!settings.showHistogram),
                            ),
                            const SizedBox(width: 6),
                            _GlassToolToggle(
                              label: '斑马纹',
                              active: settings.showZebra,
                              onTap: () => settings.setShowZebra(!settings.showZebra),
                            ),
                            const SizedBox(width: 6),
                            _GlassToolToggle(
                              label: '峰值',
                              active: settings.showPeaking,
                              activeColor: settings.peakingColor.color,
                              onTap: () => settings.setShowPeaking(!settings.showPeaking),
                            ),
                            const SizedBox(width: 6),
                            _GlassToolToggle(
                              label: '网格',
                              active: settings.showGrid,
                              onTap: () => settings.setShowGrid(!settings.showGrid),
                            ),
                            const SizedBox(width: 6),
                            _GlassToolToggle(
                              label: fillMode ? '铺满' : '3:2',
                              active: fillMode,
                              onTap: () => settings.setFillLandscape(!fillMode),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () => setState(() => _landscapeHudVisible = false),
                      child: const IosGlassPill(
                        padding: EdgeInsets.all(7),
                        child: Icon(CupertinoIcons.eye_slash, color: Colors.white, size: 16),
                      ),
                    ),
                    const SizedBox(width: 6),
                    GestureDetector(
                      onTap: () => unawaited(_toggleLandscapeFullscreen(false)),
                      child: const IosGlassPill(
                        padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(CupertinoIcons.fullscreen_exit, color: Colors.white, size: 15),
                            SizedBox(width: 4),
                            Text('退出', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Right-side shutter & record deck
            Positioned(
              right: 16,
              top: 0,
              bottom: 0,
              child: SafeArea(
                left: false,
                child: Center(
                  child: IosGlassPill(
                    borderRadius: 34,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          onPressed: isConn ? () => unawaited(ctrl.triggerAutofocus()) : null,
                          icon: const Icon(CupertinoIcons.viewfinder, color: Colors.white),
                          visualDensity: VisualDensity.compact,
                        ),
                        const SizedBox(height: 10),
                        _ShutterButton(
                          enabled: isConn,
                          brightness: Brightness.dark,
                          size: 56,
                          onTap: () => unawaited(ctrl.capturePhoto()),
                        ),
                        const SizedBox(height: 12),
                        _RecordButton(
                          enabled: isConn,
                          recording: ctrl.isRecording,
                          showLabel: false,
                          size: 42,
                          labelColor: Colors.white70,
                          onTap: () => unawaited(ctrl.toggleMovieRecording()),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Bottom floating exposure strip
            Positioned(
              left: 16,
              right: 100,
              bottom: 10,
              child: SafeArea(
                top: false,
                child: _buildParamsStrip(ctrl, Brightness.dark, overlay: true),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildParamsStrip(
    NikonZ30Controller ctrl,
    Brightness brightness, {
    required bool overlay,
  }) {
    final params = ctrl.params;
    final accent = IosPalette.accent(brightness);
    if (params.isEmpty) {
      if (overlay) return const SizedBox.shrink();
      return SizedBox(
        height: 58,
        child: Center(
          child: Text(
            '连接后显示光圈 / 快门 / ISO / 曝光补偿 / 白平衡',
            style: TextStyle(
              color: IosPalette.secondaryLabel(brightness),
              fontSize: 12,
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: overlay ? 54 : 64,
      child: ListView.separated(
        padding: EdgeInsets.symmetric(horizontal: overlay ? 0 : 12, vertical: 6),
        scrollDirection: Axis.horizontal,
        itemCount: params.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, idx) {
          final p = params[idx];
          final inner = Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                p.name,
                style: TextStyle(
                  color: overlay ? Colors.white70 : IosPalette.secondaryLabel(brightness),
                  fontSize: 10,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                p.displayValue,
                style: TextStyle(
                  color: p.writable
                      ? (overlay ? IosPalette.nikonYellow : accent)
                      : (overlay ? Colors.white70 : IosPalette.label(brightness)),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'monospace',
                ),
              ),
            ],
          );

          if (overlay) {
            return GestureDetector(
              onTap: () => unawaited(_showParamPicker(p)),
              child: IosGlassPill(
                borderRadius: 12,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 56),
                  child: inner,
                ),
              ),
            );
          }

          return Material(
            color: IosPalette.cardBackground(brightness),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: IosPalette.separator(brightness).withValues(alpha: 0.45),
                width: 0.6,
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => unawaited(_showParamPicker(p)),
              child: Container(
                constraints: const BoxConstraints(minWidth: 70),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                child: inner,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ToolChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final Color? activeColor;
  final VoidCallback onTap;

  const _ToolChip({
    required this.icon,
    required this.label,
    required this.active,
    this.activeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final tint = activeColor ?? IosPalette.accent(brightness);
    return Material(
      color: active
          ? tint.withValues(alpha: brightness == Brightness.dark ? 0.24 : 0.16)
          : IosPalette.cardBackground(brightness),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: active
              ? tint.withValues(alpha: 0.65)
              : IosPalette.separator(brightness).withValues(alpha: 0.45),
          width: 0.7,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: active ? tint : IosPalette.secondaryLabel(brightness)),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: active ? tint : IosPalette.label(brightness),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GlassToolToggle extends StatelessWidget {
  final String label;
  final bool active;
  final Color? activeColor;
  final VoidCallback onTap;

  const _GlassToolToggle({
    required this.label,
    required this.active,
    this.activeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tint = activeColor ?? IosPalette.nikonYellow;
    return GestureDetector(
      onTap: onTap,
      child: IosGlassPill(
        tintColor: active ? tint.withValues(alpha: 0.34) : Colors.black.withValues(alpha: 0.45),
        borderColor: active ? tint : Colors.white.withValues(alpha: 0.18),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Text(
          label,
          style: TextStyle(
            color: active ? tint : Colors.white,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _DeckIconButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback? onTap;

  const _DeckIconButton({
    required this.icon,
    required this.label,
    this.active = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final accent = IosPalette.accent(brightness);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: active
              ? accent.withValues(alpha: 0.18)
              : IosPalette.secondaryFill(brightness),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 46,
              height: 46,
              child: Icon(
                icon,
                size: 21,
                color: onTap == null
                    ? IosPalette.secondaryLabel(brightness).withValues(alpha: 0.4)
                    : (active ? accent : IosPalette.label(brightness)),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: IosPalette.secondaryLabel(brightness),
          ),
        ),
      ],
    );
  }
}

class _ShutterButton extends StatelessWidget {
  final bool enabled;
  final Brightness brightness;
  final double size;
  final VoidCallback onTap;

  const _ShutterButton({
    required this.enabled,
    required this.brightness,
    this.size = 66,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ringColor = brightness == Brightness.dark ? Colors.white : const Color(0xFF1C1C1E);
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Opacity(
        opacity: enabled ? 1 : 0.35,
        child: Container(
          width: size,
          height: size,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: ringColor, width: 3),
          ),
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: ringColor,
            ),
            child: Icon(
              CupertinoIcons.camera_fill,
              color: brightness == Brightness.dark ? Colors.black : Colors.white,
              size: size * 0.40,
            ),
          ),
        ),
      ),
    );
  }
}

class _RecordButton extends StatelessWidget {
  final bool enabled;
  final bool recording;
  final bool showLabel;
  final double size;
  final Color labelColor;
  final VoidCallback onTap;

  const _RecordButton({
    required this.enabled,
    required this.recording,
    this.showLabel = true,
    this.size = 46,
    required this.labelColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Opacity(
        opacity: enabled ? 1 : 0.35,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: IosPalette.iosRed.withValues(alpha: recording ? 0.25 : 0.12),
                border: Border.all(color: IosPalette.iosRed.withValues(alpha: 0.75), width: 2),
              ),
              child: Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: recording ? size * 0.38 : size * 0.48,
                  height: recording ? size * 0.38 : size * 0.48,
                  decoration: BoxDecoration(
                    color: IosPalette.iosRed,
                    borderRadius: BorderRadius.circular(recording ? 4 : size),
                  ),
                ),
              ),
            ),
            if (showLabel) ...[
              const SizedBox(height: 4),
              Text(
                recording ? '停止' : '录像',
                style: TextStyle(fontSize: 11, color: labelColor),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
