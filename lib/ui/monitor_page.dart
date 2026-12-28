import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/camera_models.dart';
import '../ptpip/nikon_z30_controller.dart';

class MonitorPage extends StatefulWidget {
  final NikonZ30Controller controller;

  const MonitorPage({super.key, required this.controller});

  @override
  State<MonitorPage> createState() => _MonitorPageState();
}

class _MonitorPageState extends State<MonitorPage> {
  static const Color _nikonYellow = Color(0xFFF5B800);

  late final TextEditingController _hostController;
  bool _showGrid = true;
  Offset? _focusPointNormalized;
  Timer? _focusHideTimer;

  @override
  void initState() {
    super.initState();
    _hostController = TextEditingController(text: widget.controller.host);
  }

  @override
  void dispose() {
    _focusHideTimer?.cancel();
    _hostController.dispose();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final mm = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final ss = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  void _showFocusIndicator(Offset norm) {
    _focusHideTimer?.cancel();
    setState(() {
      _focusPointNormalized = norm;
    });
    _focusHideTimer = Timer(const Duration(milliseconds: 1300), () {
      if (mounted) {
        setState(() {
          _focusPointNormalized = null;
        });
      }
    });
  }

  Future<void> _showParamPicker(CameraParamInfo param) async {
    if (!param.writable) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${param.name} 在当前拍摄模式下为只读')),
      );
      return;
    }
    if (param.options.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('相机未返回 ${param.name} 的可选列表')),
      );
      return;
    }

    final selected = await showModalBottomSheet<Object>(
      context: context,
      backgroundColor: const Color(0xFF171B22),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Row(
                  children: [
                    Text(
                      '调整 ${param.name}',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '当前: ${param.displayValue}',
                      style: const TextStyle(color: _nikonYellow, fontSize: 13),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Colors.white12),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: param.options.length,
                  itemBuilder: (_, idx) {
                    final opt = param.options[idx];
                    final isCurrent = opt.value == param.currentValue;
                    return ListTile(
                      dense: true,
                      title: Text(
                        opt.label,
                        style: TextStyle(
                          color: isCurrent ? _nikonYellow : Colors.white,
                          fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                      trailing: isCurrent
                          ? const Icon(Icons.check, color: _nikonYellow, size: 18)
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final isConn = ctrl.isConnected;
        final isBusy = ctrl.phase == ConnectionPhase.connecting ||
            ctrl.phase == ConnectionPhase.reconnecting;

        return SafeArea(
          bottom: false,
          child: Column(
            children: [
              _buildConnectionBar(ctrl, isConn, isBusy),
              Expanded(
                child: _buildViewport(ctrl),
              ),
              _buildParamsStrip(ctrl),
              _buildControlDeck(ctrl, isConn),
            ],
          ),
        );
      },
    );
  }

  Widget _buildConnectionBar(
    NikonZ30Controller ctrl,
    bool isConn,
    bool isBusy,
  ) {
    final dotColor = switch (ctrl.phase) {
      ConnectionPhase.connected => const Color(0xFF4CAF50),
      ConnectionPhase.connecting || ConnectionPhase.reconnecting => _nikonYellow,
      ConnectionPhase.error => const Color(0xFFEF5350),
      ConnectionPhase.disconnected => Colors.white38,
    };

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: const BoxDecoration(
        color: Color(0xFF14181F),
        border: Border(bottom: BorderSide(color: Colors.white12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 36,
                  child: TextField(
                    controller: _hostController,
                    enabled: !isConn && !isBusy,
                    keyboardType: TextInputType.url,
                    style: const TextStyle(fontSize: 13.5, fontFamily: 'monospace'),
                    decoration: InputDecoration(
                      labelText: '相机 IP',
                      labelStyle: const TextStyle(fontSize: 11, color: Colors.white54),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
                      filled: true,
                      fillColor: const Color(0xFF0D0F12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(color: Colors.white24),
                      ),
                    ),
                    onChanged: ctrl.setHost,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (ctrl.batteryLevel != null && isConn)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(
                    color: Colors.white10,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        ctrl.batteryLevel! > 20
                            ? Icons.battery_std
                            : Icons.battery_alert,
                        size: 14,
                        color: ctrl.batteryLevel! > 20
                            ? Colors.greenAccent
                            : Colors.redAccent,
                      ),
                      const SizedBox(width: 2),
                      Text(
                        '${ctrl.batteryLevel}%',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
              FilledButton(
                onPressed: isBusy
                    ? null
                    : () {
                        if (isConn) {
                          unawaited(ctrl.disconnect());
                        } else {
                          unawaited(ctrl.connect(host: _hostController.text));
                        }
                      },
                style: FilledButton.styleFrom(
                  backgroundColor: isConn ? Colors.white12 : _nikonYellow,
                  foregroundColor: isConn ? Colors.white : Colors.black,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  minimumSize: const Size(64, 36),
                ),
                child: Text(
                  isBusy
                      ? '连接中'
                      : isConn
                          ? '断开'
                          : '连接',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  ctrl.statusMessage +
                      (ctrl.boundLocalIp != null ? '  ·  本机 ${ctrl.boundLocalIp}' : ''),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, color: Colors.white54),
                ),
              ),
              if (ctrl.liveViewEnabled && ctrl.liveViewFps > 0)
                Text(
                  '${ctrl.liveViewFps.toStringAsFixed(1)} FPS',
                  style: const TextStyle(
                    fontSize: 11,
                    color: _nikonYellow,
                    fontFamily: 'monospace',
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildViewport(NikonZ30Controller ctrl) {
    final frame = ctrl.currentFrame;

    return Container(
      margin: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: ctrl.isRecording ? Colors.redAccent : Colors.white12,
          width: ctrl.isRecording ? 3.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              if (!ctrl.isConnected || frame == null) return;
              final local = details.localPosition;
              final nx = (local.dx / constraints.maxWidth).clamp(0.0, 1.0);
              final ny = (local.dy / constraints.maxHeight).clamp(0.0, 1.0);
              _showFocusIndicator(Offset(nx, ny));
              unawaited(ctrl.focusAtNormalized(nx, ny));
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (frame != null)
                  Image.memory(
                    frame,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                    filterQuality: FilterQuality.low,
                  )
                else
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          ctrl.isConnected ? Icons.videocam_outlined : Icons.wifi_off,
                          size: 46,
                          color: Colors.white24,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          ctrl.isConnected
                              ? (ctrl.liveViewEnabled
                                  ? '等待相机实时取景画面...'
                                  : '实时取景已暂停')
                              : '先让 iPhone 连上 Z30 热点\n然后点击右上角「连接」',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white54, fontSize: 13),
                        ),
                        if (ctrl.errorMessage != null) ...[
                          const SizedBox(height: 8),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: Text(
                              ctrl.errorMessage!,
                              textAlign: TextAlign.center,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.redAccent, fontSize: 11.5),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                if (_showGrid && frame != null)
                  IgnorePointer(
                    child: CustomPaint(painter: _RuleOfThirdsPainter()),
                  ),
                if (_focusPointNormalized != null)
                  Positioned(
                    left: _focusPointNormalized!.dx * constraints.maxWidth - 26,
                    top: _focusPointNormalized!.dy * constraints.maxHeight - 26,
                    child: IgnorePointer(
                      child: Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          border: Border.all(color: _nikonYellow, width: 2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ),
                if (ctrl.isRecording)
                  Positioned(
                    top: 10,
                    left: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.redAccent,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.fiber_manual_record, color: Colors.white, size: 12),
                          const SizedBox(width: 4),
                          Text(
                            'REC ${_formatDuration(ctrl.recordingDuration)}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _OverlayChipButton(
                        icon: Icons.grid_3x3,
                        active: _showGrid,
                        tooltip: '三分构图线',
                        onTap: () => setState(() => _showGrid = !_showGrid),
                      ),
                      const SizedBox(width: 6),
                      if (ctrl.isConnected)
                        _OverlayChipButton(
                          icon: Icons.refresh,
                          active: false,
                          tooltip: '刷新参数',
                          onTap: () => unawaited(ctrl.refreshParameters()),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildParamsStrip(NikonZ30Controller ctrl) {
    final params = ctrl.params;
    return SizedBox(
      height: 62,
      child: params.isEmpty
          ? const Center(
              child: Text(
                '连接后显示光圈 / 快门 / ISO / 曝光补偿 / 白平衡',
                style: TextStyle(color: Colors.white38, fontSize: 12),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              scrollDirection: Axis.horizontal,
              itemCount: params.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, idx) {
                final p = params[idx];
                return InkWell(
                  onTap: () => unawaited(_showParamPicker(p)),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 74),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF171B22),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: p.writable ? Colors.white12 : Colors.white10,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          p.name,
                          style: const TextStyle(color: Colors.white54, fontSize: 10.5),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          p.displayValue,
                          style: TextStyle(
                            color: p.writable ? _nikonYellow : Colors.white70,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }

  Widget _buildControlDeck(NikonZ30Controller ctrl, bool isConn) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      decoration: const BoxDecoration(
        color: Color(0xFF14181F),
        border: Border(top: BorderSide(color: Colors.white12)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _SmallActionButton(
            icon: ctrl.liveViewEnabled ? Icons.visibility : Icons.visibility_off,
            label: ctrl.liveViewEnabled ? '取景开' : '取景关',
            active: ctrl.liveViewEnabled,
            onPressed: isConn
                ? () {
                    if (ctrl.liveViewEnabled) {
                      unawaited(ctrl.stopLiveView());
                    } else {
                      unawaited(ctrl.startLiveView());
                    }
                  }
                : null,
          ),
          _SmallActionButton(
            icon: Icons.center_focus_strong,
            label: '对焦',
            onPressed: isConn ? () => unawaited(ctrl.triggerAutofocus()) : null,
          ),
          // Main Shutter button
          GestureDetector(
            onTap: isConn ? () => unawaited(ctrl.capturePhoto()) : null,
            child: Opacity(
              opacity: isConn ? 1 : 0.35,
              child: Container(
                width: 68,
                height: 68,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 3),
                ),
                child: Container(
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white,
                  ),
                  child: const Icon(Icons.camera_alt, color: Colors.black, size: 28),
                ),
              ),
            ),
          ),
          // Record Video button
          GestureDetector(
            onTap: isConn ? () => unawaited(ctrl.toggleMovieRecording()) : null,
            child: Opacity(
              opacity: isConn ? 1 : 0.35,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: ctrl.isRecording ? Colors.redAccent.withValues(alpha: 0.25) : Colors.white10,
                      border: Border.all(
                        color: ctrl.isRecording ? Colors.redAccent : Colors.white24,
                        width: 2,
                      ),
                    ),
                    child: Center(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: ctrl.isRecording ? 18 : 22,
                        height: ctrl.isRecording ? 18 : 22,
                        decoration: BoxDecoration(
                          color: Colors.redAccent,
                          borderRadius: BorderRadius.circular(ctrl.isRecording ? 4 : 11),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    ctrl.isRecording ? '停止' : '录像',
                    style: const TextStyle(fontSize: 10.5, color: Colors.white70),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OverlayChipButton extends StatelessWidget {
  final IconData icon;
  final bool active;
  final String tooltip;
  final VoidCallback onTap;

  const _OverlayChipButton({
    required this.icon,
    required this.active,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? const Color(0xFFF5B800).withValues(alpha: 0.28) : Colors.black54,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(
              icon,
              size: 18,
              color: active ? const Color(0xFFF5B800) : Colors.white70,
            ),
          ),
        ),
      ),
    );
  }
}

class _SmallActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback? onPressed;

  const _SmallActionButton({
    required this.icon,
    required this.label,
    this.active = false,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          onPressed: onPressed,
          icon: Icon(icon),
          color: active ? const Color(0xFFF5B800) : Colors.white,
          style: IconButton.styleFrom(
            backgroundColor: Colors.white10,
            minimumSize: const Size(48, 48),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            color: onPressed != null ? Colors.white70 : Colors.white30,
          ),
        ),
      ],
    );
  }
}

class _RuleOfThirdsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white24
      ..strokeWidth = 0.8;
    for (var i = 1; i <= 2; i++) {
      final dx = size.width * i / 3;
      final dy = size.height * i / 3;
      canvas.drawLine(Offset(dx, 0), Offset(dx, size.height), paint);
      canvas.drawLine(Offset(0, dy), Offset(size.width, dy), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
