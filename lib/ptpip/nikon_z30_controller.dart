import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/camera_models.dart';
import 'ptpip_client.dart';
import 'ptpip_codec.dart';
import 'ptpip_constants.dart';

/// High-level state controller for Nikon Z30 over Wi-Fi PTP/IP.
class NikonZ30Controller extends ChangeNotifier {
  static const int _maxLogs = 500;
  static const int _downloadChunkSize = 2 * 1024 * 1024; // 2 MB fallback chunk
  static const int _galleryPageSize = 40;
  static const int _writeBufferThreshold = 128 * 1024; // 128 KB write buffer

  static const List<({int code, String name})> _trackedProps = [
    (code: PtpPropCode.fNumber, name: '光圈'),
    (code: PtpPropCode.nikonExposureTime, name: '快门'),
    (code: PtpPropCode.exposureIndex, name: 'ISO'),
    (code: PtpPropCode.exposureBiasCompensation, name: '曝光补偿'),
    (code: PtpPropCode.whiteBalance, name: '白平衡'),
  ];

  final PtpipClient _client;
  final List<LogEntry> _logs = [];

  ConnectionPhase _phase = ConnectionPhase.disconnected;
  String _host = '192.168.1.1';
  String _statusMessage = '未连接';
  String? _errorMessage;
  bool _userRequestedDisconnect = false;
  bool _reconnectScheduled = false;

  CameraDeviceSummary? _deviceInfo;
  int? _batteryLevel;
  final Map<int, CameraParamInfo> _params = {};

  // Live View state (frame bytes use a dedicated ValueNotifier so only the canvas rebuilds)
  final ValueNotifier<Uint8List?> liveViewFrameNotifier = ValueNotifier<Uint8List?>(null);
  bool _liveViewEnabled = false;
  bool _liveViewPausedForGallery = false;
  bool _liveViewLoopRunning = false;
  int _liveViewHeaderLen = 0;
  int _liveViewWidth = 0;
  int _liveViewHeight = 0;
  int _frameCount = 0;
  DateTime _fpsWindowStart = DateTime.now();
  double _liveViewFps = 0.0;
  List<int> _supportedLiveViewSizes = const [];
  int? _currentLiveViewSizeValue;
  List<int> _supportedLiveViewCompressions = const [];
  int? _currentLiveViewCompressionValue;
  int? _liveViewCompressionDataType;
  int _targetCompressionLevel = 2; // Sweet spot for Z30 2.4GHz Wi-Fi
  bool _logNextFrameSize = true;

  // Movie recording state
  bool _isRecording = false;
  DateTime? _recordingStartedAt;
  Timer? _recordingTimer;
  Duration _recordingDuration = Duration.zero;

  // Gallery state
  bool _isLoadingGallery = false;
  bool _isLoadingMoreGallery = false;
  bool _isDownloading = false;
  double _downloadProgress = 0.0;
  double _downloadSpeedMBps = 0.0;
  String _downloadStatus = '';
  List<PhotoItem> _photos = [];
  List<int> _allHandlesDesc = [];
  int _loadedHandleCount = 0;
  bool _thumbLoadCancelled = false;

  // Optional custom temp directory (used by unit tests)
  final Future<Directory> Function()? _tempDirProvider;

  NikonZ30Controller({
    PtpipClient? client,
    this._tempDirProvider,
  }) : _client = client ?? PtpipClient() {
    _client.onLog = _handleClientLog;
    _client.onEvent = _handleCameraEvent;
    _client.onDisconnected = _handleUnexpectedDisconnect;
  }

  // Public getters
  ConnectionPhase get phase => _phase;
  bool get isConnected => _phase == ConnectionPhase.connected;
  String get host => _host;
  String get statusMessage => _statusMessage;
  String? get errorMessage => _errorMessage;
  String? get boundLocalIp => _client.boundLocalIp;
  String? get cameraName => _deviceInfo?.model.isNotEmpty == true
      ? _deviceInfo!.model
      : _client.cameraName;
  CameraDeviceSummary? get deviceInfo => _deviceInfo;
  int? get batteryLevel => _batteryLevel;
  List<CameraParamInfo> get params =>
      _trackedProps.map((e) => _params[e.code]).whereType<CameraParamInfo>().toList();
  CameraParamInfo? paramByCode(int code) => _params[code];

  bool get liveViewEnabled => _liveViewEnabled;
  bool get liveViewPausedForGallery => _liveViewPausedForGallery;
  Uint8List? get currentFrame => liveViewFrameNotifier.value;
  double get liveViewFps => _liveViewFps;
  int get liveViewHeaderLen => _liveViewHeaderLen;
  int get liveViewWidth => _liveViewWidth;
  int get liveViewHeight => _liveViewHeight;
  List<int> get supportedLiveViewSizes => List.unmodifiable(_supportedLiveViewSizes);
  int? get currentLiveViewSizeValue => _currentLiveViewSizeValue;
  List<int> get supportedLiveViewCompressions =>
      List.unmodifiable(_supportedLiveViewCompressions);
  int? get currentLiveViewCompressionValue => _currentLiveViewCompressionValue;

  void setTargetCompressionLevel(int level) {
    _targetCompressionLevel = level.clamp(0, 5);
  }

  void updateDecodedLiveViewSize(int width, int height) {
    if (width == _liveViewWidth && height == _liveViewHeight) return;
    final firstSeen = _liveViewWidth == 0 && _liveViewHeight == 0;
    _liveViewWidth = width;
    _liveViewHeight = height;
    if (firstSeen && width > 0 && height > 0) {
      _addLog(LogLevel.info, 'LiveView 实际画面: $width×$height');
    }
    notifyListeners();
  }

  bool get isRecording => _isRecording;
  Duration get recordingDuration => _recordingDuration;

  bool get isLoadingGallery => _isLoadingGallery;
  bool get isLoadingMoreGallery => _isLoadingMoreGallery;
  bool get hasMorePhotos => _loadedHandleCount < _allHandlesDesc.length;
  int get totalPhotoHandlesCount => _allHandlesDesc.length;
  bool get isDownloading => _isDownloading;
  double get downloadProgress => _downloadProgress;
  double get downloadSpeedMBps => _downloadSpeedMBps;
  String get downloadStatus => _downloadStatus;
  List<PhotoItem> get photos => List.unmodifiable(_photos);

  List<LogEntry> get logs => List.unmodifiable(_logs);

  void _addLog(LogLevel level, String message) {
    _logs.add(
      LogEntry(
        timestamp: DateTime.now(),
        level: level,
        message: message,
      ),
    );
    if (_logs.length > _maxLogs) {
      _logs.removeRange(0, _logs.length - _maxLogs);
    }
    notifyListeners();
  }

  void _handleClientLog(
    String message, {
    bool isTx = false,
    bool isRx = false,
    bool isError = false,
    bool isWarn = false,
  }) {
    final level = isError
        ? LogLevel.error
        : isWarn
            ? LogLevel.warn
            : isTx
                ? LogLevel.tx
                : isRx
                    ? LogLevel.rx
                    : LogLevel.info;
    _addLog(level, message);
  }

  void clearLogs() {
    _logs.clear();
    notifyListeners();
  }

  String exportLogsText() {
    return _logs.map((e) => e.toFormattedLine()).join('\n');
  }

  void setHost(String value) {
    final trimmed = value.trim();
    if (trimmed.isNotEmpty) {
      _host = trimmed;
      notifyListeners();
    }
  }

  Future<void> connect({String? host, int port = PtpipClient.defaultPort}) async {
    if (host != null && host.trim().isNotEmpty) {
      _host = host.trim();
    }
    _userRequestedDisconnect = false;
    _errorMessage = null;
    _phase = ConnectionPhase.connecting;
    _statusMessage = '正在连接 $_host...';
    notifyListeners();

    try {
      await _client.connect(host: _host, port: port);

      // OpenSession (0x1002), sessionId = 1
      final openResp = await _client.sendCommand(
        PtpOpCode.openSession,
        params: const [1],
        verboseLog: true,
      );
      if (!openResp.isOk && openResp.responseCode != PtpResponseCode.sessionAlreadyOpen) {
        throw PtpipException(
          'OpenSession 失败',
          code: openResp.responseCode,
        );
      }

      // Fetch DeviceInfo
      final infoResp = await _client.sendCommand(
        PtpOpCode.getDeviceInfo,
        verboseLog: true,
      );
      if (infoResp.isOk && infoResp.data.isNotEmpty) {
        try {
          _deviceInfo = PtpipCodec.parseDeviceInfo(infoResp.data);
          _addLog(
            LogLevel.info,
            '设备识别: ${_deviceInfo!.manufacturer} ${_deviceInfo!.model} (固件 ${_deviceInfo!.deviceVersion})',
          );
        } catch (e) {
          _addLog(LogLevel.warn, '解析 DeviceInfo 失败: $e');
        }
      }

      _phase = ConnectionPhase.connected;
      _statusMessage = '已连接 ${cameraName ?? _host}';
      notifyListeners();

      // Load initial camera parameters & maximize LiveView quality automatically
      await refreshParameters();
      await _configureOptimalLiveView();

      // Automatically start Live View when connected
      if (!_liveViewPausedForGallery) {
        await startLiveView();
      }
    } catch (e) {
      _phase = ConnectionPhase.error;
      final localIp = _client.boundLocalIp;
      if (_host == '192.168.1.1' &&
          localIp != null &&
          !localIp.startsWith('192.168.1.')) {
        _errorMessage =
            '当前 Wi-Fi ($localIp) 不是 Z30 热点，请先在 iPhone 无线局域网中切回 Z30 Wi-Fi';
      } else {
        _errorMessage = e.toString();
      }
      _statusMessage = '连接失败';
      _addLog(LogLevel.error, '连接流程失败: $e');
      await _client.disconnect(silent: true);
      notifyListeners();
    }
  }

  Future<void> disconnect() async {
    _userRequestedDisconnect = true;
    _thumbLoadCancelled = true;
    _stopRecordingTimer();
    _isRecording = false;
    await stopLiveView(sendCommand: isConnected);

    if (_client.isConnected) {
      try {
        await _client.sendCommand(
          PtpOpCode.closeSession,
          timeout: const Duration(seconds: 2),
          verboseLog: true,
        );
      } catch (_) {}
    }
    await _client.disconnect();

    _phase = ConnectionPhase.disconnected;
    _statusMessage = '已断开';
    _errorMessage = null;
    _liveViewFps = 0;
    notifyListeners();
  }

  void _handleUnexpectedDisconnect(Object? error) {
    _liveViewLoopRunning = false;
    _liveViewEnabled = false;
    _liveViewFps = 0;
    _stopRecordingTimer();
    _isRecording = false;

    if (_userRequestedDisconnect) {
      _phase = ConnectionPhase.disconnected;
      _statusMessage = '已断开';
      notifyListeners();
      return;
    }

    _phase = ConnectionPhase.error;
    _errorMessage = error?.toString() ?? '连接意外中断';
    _statusMessage = '连接中断';
    notifyListeners();
  }

  /// Called when app returns to foreground. Silently reconnects if dropped.
  Future<void> handleAppResumed() async {
    if (_userRequestedDisconnect || _reconnectScheduled) return;
    if (_phase == ConnectionPhase.connected && _client.isConnected) {
      // Quick liveness ping via battery level
      try {
        await _readBattery();
        return;
      } catch (_) {
        _addLog(LogLevel.warn, '后台恢复后检测到连接已失效，尝试自动重连...');
      }
    }

    if (_phase == ConnectionPhase.error ||
        (_phase == ConnectionPhase.connected && !_client.isConnected)) {
      _reconnectScheduled = true;
      _phase = ConnectionPhase.reconnecting;
      _statusMessage = '正在自动重连...';
      notifyListeners();
      try {
        await connect(host: _host);
      } finally {
        _reconnectScheduled = false;
      }
    }
  }

  void _handleCameraEvent(PtpEvent event) {
    _addLog(
      LogLevel.rx,
      'EVENT ${PtpEventCode.describe(event.eventCode)} params=${event.params}',
    );
    switch (event.eventCode) {
      case PtpEventCode.devicePropChanged:
        if (event.params.isNotEmpty) {
          final propCode = event.params.first;
          unawaited(_refreshSingleParam(propCode));
        }
        break;
      case PtpEventCode.objectAdded:
        _addLog(LogLevel.info, '检测到新拍摄文件，可在相册页刷新查看');
        break;
      default:
        break;
    }
  }

  Future<void> refreshParameters() async {
    if (!_client.isConnected) return;
    await _readBattery();

    for (final entry in _trackedProps) {
      await _refreshSingleParam(entry.code, displayName: entry.name);
    }
    notifyListeners();
  }

  Future<void> _readBattery() async {
    if (!_client.isConnected) return;
    try {
      final resp = await _client.sendCommand(
        PtpOpCode.getDevicePropValue,
        params: const [PtpPropCode.batteryLevel],
        priority: CommandPriority.high,
        timeout: const Duration(seconds: 4),
      );
      if (resp.isOk && resp.data.isNotEmpty) {
        _batteryLevel = resp.data.first;
      }
    } catch (e) {
      _addLog(LogLevel.warn, '读取电量失败: $e');
    }
  }

  Future<void> _refreshSingleParam(int propCode, {String? displayName}) async {
    if (!_client.isConnected) return;
    if (propCode == PtpPropCode.batteryLevel) {
      await _readBattery();
      notifyListeners();
      return;
    }

    final meta = _trackedProps.where((e) => e.code == propCode).firstOrNull;
    final name = displayName ?? meta?.name;
    if (name == null) return;

    try {
      final resp = await _client.sendCommand(
        PtpOpCode.getDevicePropDesc,
        params: [propCode],
        priority: CommandPriority.high,
        timeout: const Duration(seconds: 4),
      );
      if (!resp.isOk || resp.data.isEmpty) {
        // Fallback for shutter speed if camera only exposes standard 0x500D
        if (propCode == PtpPropCode.nikonExposureTime) {
          final stdResp = await _client.sendCommand(
            PtpOpCode.getDevicePropDesc,
            params: const [PtpPropCode.exposureTime],
            priority: CommandPriority.high,
            timeout: const Duration(seconds: 4),
          );
          if (stdResp.isOk && stdResp.data.isNotEmpty) {
            final parsed = PtpipCodec.parseDevicePropDesc(stdResp.data);
            _params[propCode] = _buildParamInfo(
              propCode: PtpPropCode.exposureTime,
              name: name,
              parsed: parsed,
            );
          }
        }
        return;
      }

      final parsed = PtpipCodec.parseDevicePropDesc(resp.data);
      _params[propCode] = _buildParamInfo(
        propCode: propCode,
        name: name,
        parsed: parsed,
      );
      notifyListeners();
    } catch (e) {
      _addLog(LogLevel.warn, '读取参数 $name (0x${propCode.toRadixString(16)}) 失败: $e');
    }
  }

  CameraParamInfo _buildParamInfo({
    required int propCode,
    required String name,
    required ParsedDevicePropDesc parsed,
  }) {
    final options = parsed.enumValues
        .map(
          (v) => CameraParamOption(
            value: v,
            label: PtpipCodec.formatPropValue(propCode, v),
          ),
        )
        .toList();
    return CameraParamInfo(
      propCode: propCode,
      name: name,
      dataType: parsed.dataType,
      writable: parsed.writable,
      currentValue: parsed.currentValue,
      displayValue: PtpipCodec.formatPropValue(propCode, parsed.currentValue),
      options: options,
    );
  }

  Future<bool> setParameter(CameraParamInfo param, Object newValue) async {
    if (!_client.isConnected) return false;
    try {
      final writer = PtpWriter()..writeTypedValue(param.dataType, newValue);
      final resp = await _client.sendCommand(
        PtpOpCode.setDevicePropValue,
        params: [param.propCode],
        dataOut: writer.toBytes(),
        priority: CommandPriority.high,
        verboseLog: true,
      );
      if (!resp.isOk) {
        _addLog(
          LogLevel.error,
          '修改 ${param.name} 失败: ${PtpResponseCode.describe(resp.responseCode)}',
        );
        return false;
      }

      final label = PtpipCodec.formatPropValue(param.propCode, newValue);
      _addLog(LogLevel.info, '已修改 ${param.name} -> $label');
      final storageKey = param.propCode == PtpPropCode.exposureTime
          ? PtpPropCode.nikonExposureTime
          : param.propCode;
      final existing = _params[storageKey];
      if (existing != null) {
        _params[storageKey] = existing.copyWith(
          currentValue: newValue,
          displayValue: label,
        );
        notifyListeners();
      }
      return true;
    } catch (e) {
      _addLog(LogLevel.error, '修改 ${param.name} 异常: $e');
      return false;
    }
  }

  Future<void> setLiveViewPausedForGallery(bool paused) async {
    if (_liveViewPausedForGallery == paused) return;
    _liveViewPausedForGallery = paused;
    if (paused) {
      _addLog(LogLevel.info, '进入相册页：自动暂停实时取景以释放 2.4GHz 带宽');
      await stopLiveView(sendCommand: false);
    } else {
      _thumbLoadCancelled = true;
      if (isConnected && !_liveViewEnabled) {
        _addLog(LogLevel.info, '返回监视器：恢复实时取景');
        await startLiveView();
      }
    }
    notifyListeners();
  }

  Future<void> startLiveView() async {
    if (!_client.isConnected) return;
    try {
      final resp = await _client.sendCommand(
        PtpOpCode.nikonStartLiveView,
        priority: CommandPriority.high,
        verboseLog: true,
      );
      if (!resp.isOk) {
        _addLog(
          LogLevel.warn,
          'StartLiveView 返回 ${PtpResponseCode.describe(resp.responseCode)}（继续尝试拉帧）',
        );
      }
      _liveViewEnabled = true;
      _frameCount = 0;
      _fpsWindowStart = DateTime.now();
      notifyListeners();
      _ensureLiveViewLoop();
    } catch (e) {
      _addLog(LogLevel.error, '启动实时取景失败: $e');
    }
  }

  Future<void> stopLiveView({bool sendCommand = true}) async {
    _liveViewEnabled = false;
    _liveViewFps = 0;
    notifyListeners();
    if (sendCommand && _client.isConnected) {
      try {
        await _client.sendCommand(
          PtpOpCode.nikonEndLiveView,
          priority: CommandPriority.high,
          timeout: const Duration(seconds: 3),
          verboseLog: true,
        );
      } catch (_) {}
    }
  }

  void _ensureLiveViewLoop() {
    if (_liveViewLoopRunning) return;
    _liveViewLoopRunning = true;
    unawaited(_liveViewLoop());
  }

  /// Automatically configures Nikon LiveView to the highest supported
  /// resolution (`0xD1AC`) and highest quality compression (`0xD1BC`).
  Future<void> _configureOptimalLiveView() async {
    if (!_client.isConnected) return;

    // 1. Maximize LiveView image size (0xD1AC: e.g. 3 = XGA)
    try {
      final resp = await _client.sendCommand(
        PtpOpCode.getDevicePropDesc,
        params: const [PtpPropCode.nikonLiveViewImageSize],
        priority: CommandPriority.high,
        timeout: const Duration(seconds: 4),
      );
      if (resp.isOk && resp.data.isNotEmpty) {
        final parsed = PtpipCodec.parseDevicePropDesc(resp.data);
        final current = parsed.currentValue is int ? parsed.currentValue as int : null;
        final supported = parsed.enumValues.whereType<int>().toList()..sort();
        _supportedLiveViewSizes = supported;
        _currentLiveViewSizeValue = current;
        _addLog(
          LogLevel.info,
          'LiveView 分辨率档位: current=$current supported=$supported',
        );
        if (parsed.writable && supported.isNotEmpty) {
          final maxVal = supported.last;
          if (current != maxVal) {
            final writer = PtpWriter()..writeTypedValue(parsed.dataType, maxVal);
            final setResp = await _client.sendCommand(
              PtpOpCode.setDevicePropValue,
              params: const [PtpPropCode.nikonLiveViewImageSize],
              dataOut: writer.toBytes(),
              priority: CommandPriority.high,
              timeout: const Duration(seconds: 4),
              verboseLog: true,
            );
            if (setResp.isOk) {
              _currentLiveViewSizeValue = maxVal;
              _addLog(LogLevel.info, '已自动拉满 LiveView 分辨率: 0xD1AC=$maxVal');
            }
          }
        }
      }
    } catch (e) {
      _addLog(LogLevel.warn, '自动配置 LiveView 分辨率失败: $e');
    }

    // 2. Tune LiveView compression quality (0xD1BC) to sweet spot (default 2)
    try {
      final resp = await _client.sendCommand(
        PtpOpCode.getDevicePropDesc,
        params: const [PtpPropCode.nikonLiveViewImageCompression],
        priority: CommandPriority.high,
        timeout: const Duration(seconds: 4),
      );
      if (resp.isOk && resp.data.isNotEmpty) {
        final parsed = PtpipCodec.parseDevicePropDesc(resp.data);
        final current = parsed.currentValue is int ? parsed.currentValue as int : null;
        final supported = parsed.enumValues.whereType<int>().toList()..sort();
        _liveViewCompressionDataType = parsed.dataType;
        _supportedLiveViewCompressions = supported;
        _currentLiveViewCompressionValue = current;
        _addLog(
          LogLevel.info,
          'LiveView 压缩档位: current=$current supported=$supported',
        );
        if (parsed.writable && supported.isNotEmpty) {
          final target = _closestSupported(supported, _targetCompressionLevel);
          if (current != target) {
            final writer = PtpWriter()..writeTypedValue(parsed.dataType, target);
            final setResp = await _client.sendCommand(
              PtpOpCode.setDevicePropValue,
              params: const [PtpPropCode.nikonLiveViewImageCompression],
              dataOut: writer.toBytes(),
              priority: CommandPriority.high,
              timeout: const Duration(seconds: 4),
              verboseLog: true,
            );
            if (setResp.isOk) {
              _currentLiveViewCompressionValue = target;
              _logNextFrameSize = true;
              _addLog(
                LogLevel.info,
                '已配置 LiveView 画质甜点: 0xD1BC=$target (可选: $supported)',
              );
            } else {
              _addLog(
                LogLevel.warn,
                '设置 LiveView 压缩档位返回 ${PtpResponseCode.describe(setResp.responseCode)}',
              );
            }
          }
        }
      }
    } catch (e) {
      // Optional vendor property; log quietly and continue
      _addLog(LogLevel.info, '相机不支持 0xD1BC 压缩调节: $e');
    }

    notifyListeners();
  }

  int _closestSupported(List<int> sortedValues, int desired) {
    return sortedValues.reduce(
      (a, b) => (a - desired).abs() <= (b - desired).abs() ? a : b,
    );
  }

  /// Applies a user-tuned `0xD1BC` compression level (0=fastest..5=highest quality).
  Future<bool> applyLiveViewCompressionLevel(int level) async {
    _targetCompressionLevel = level.clamp(0, 5);
    if (!_client.isConnected) return false;
    final target = _supportedLiveViewCompressions.isNotEmpty
        ? _closestSupported(_supportedLiveViewCompressions, _targetCompressionLevel)
        : _targetCompressionLevel;
    final dataType = _liveViewCompressionDataType ?? PtpDataType.uint8;

    final wasRunning = _liveViewEnabled;
    if (wasRunning) {
      await stopLiveView(sendCommand: true);
    }
    try {
      final writer = PtpWriter()..writeTypedValue(dataType, target);
      final resp = await _client.sendCommand(
        PtpOpCode.setDevicePropValue,
        params: const [PtpPropCode.nikonLiveViewImageCompression],
        dataOut: writer.toBytes(),
        priority: CommandPriority.high,
        timeout: const Duration(seconds: 4),
        verboseLog: true,
      );
      if (resp.isOk) {
        _currentLiveViewCompressionValue = target;
        _logNextFrameSize = true;
        _addLog(LogLevel.info, '已更新图传画质/帧率平衡: 0xD1BC=$target');
      } else {
        _addLog(
          LogLevel.warn,
          '更新 0xD1BC 返回 ${PtpResponseCode.describe(resp.responseCode)}',
        );
      }
      return resp.isOk;
    } catch (e) {
      _addLog(LogLevel.warn, '更新 0xD1BC 异常: $e');
      return false;
    } finally {
      if (wasRunning && _client.isConnected && !_liveViewPausedForGallery) {
        await startLiveView();
      }
      notifyListeners();
    }
  }

  Future<void> _liveViewLoop() async {
    var consecutiveErrors = 0;
    try {
      while (_liveViewEnabled && _client.isConnected && !_liveViewPausedForGallery) {
        try {
          final resp = await _client.sendCommand(
            PtpOpCode.nikonGetLiveViewImage,
            priority: CommandPriority.normal,
            timeout: const Duration(seconds: 6),
          );
          if (!_liveViewEnabled || !_client.isConnected || _liveViewPausedForGallery) {
            break;
          }
          if (resp.isOk && resp.data.isNotEmpty) {
            final frame = PtpipCodec.extractLiveViewJpeg(
              resp.data,
              hintOffset: _liveViewHeaderLen,
            );
            if (frame != null) {
              if (_logNextFrameSize || _liveViewHeaderLen != frame.headerLength) {
                _logNextFrameSize = false;
                _liveViewHeaderLen = frame.headerLength;
                _addLog(
                  LogLevel.info,
                  'LiveView 帧头=${frame.headerLength}B，JPEG=${frame.jpegBytes.length}B',
                );
              }
              // Only repaint LiveViewCanvas on every frame; notify outer UI once per second for FPS
              liveViewFrameNotifier.value = frame.jpegBytes;
              _frameCount++;
              final elapsedMs =
                  DateTime.now().difference(_fpsWindowStart).inMilliseconds;
              if (elapsedMs >= 1000) {
                _liveViewFps = _frameCount * 1000.0 / elapsedMs;
                _frameCount = 0;
                _fpsWindowStart = DateTime.now();
                notifyListeners();
              }
              consecutiveErrors = 0;
            }
            // Yield microtask instead of Timer(1ms) which iOS aligns to 8-16ms
            await Future<void>.value();
          } else {
            consecutiveErrors++;
            if (resp.responseCode == PtpResponseCode.nikonNotLiveView) {
              _addLog(LogLevel.warn, '相机退出 LiveView，等待就绪后重新开启');
              await Future<void>.delayed(const Duration(milliseconds: 120));
              try {
                await _client.sendCommand(
                  PtpOpCode.nikonDeviceReady,
                  priority: CommandPriority.high,
                  timeout: const Duration(seconds: 2),
                );
              } catch (_) {}
              await _client.sendCommand(
                PtpOpCode.nikonStartLiveView,
                priority: CommandPriority.high,
              );
            }
            await Future<void>.delayed(const Duration(milliseconds: 120));
          }
        } catch (e) {
          consecutiveErrors++;
          if (consecutiveErrors == 1 || consecutiveErrors % 10 == 0) {
            _addLog(LogLevel.warn, '拉取取景帧失败 (x$consecutiveErrors): $e');
          }
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }

        if (consecutiveErrors >= 20) {
          _addLog(LogLevel.error, 'LiveView 连续失败过多，已暂停');
          _liveViewEnabled = false;
          notifyListeners();
          break;
        }
      }
    } finally {
      _liveViewLoopRunning = false;
    }
  }

  Future<void> triggerAutofocus() async {
    if (!_client.isConnected) return;
    try {
      final resp = await _client.sendCommand(
        PtpOpCode.nikonAfDrive,
        priority: CommandPriority.high,
        verboseLog: true,
      );
      if (resp.isOk) {
        _addLog(LogLevel.info, '自动对焦完成');
      } else {
        _addLog(
          LogLevel.warn,
          '对焦结果: ${PtpResponseCode.describe(resp.responseCode)}',
        );
      }
    } catch (e) {
      _addLog(LogLevel.error, '触发对焦失败: $e');
    }
  }

  /// Touch-to-focus using normalized coordinates [0.0..1.0].
  /// Maps to Z30 LiveView coordinate space (typically 640x424).
  Future<void> focusAtNormalized(double nx, double ny) async {
    if (!_client.isConnected) return;
    final x = (nx.clamp(0.05, 0.95) * 640).round();
    final y = (ny.clamp(0.05, 0.95) * 424).round();
    _addLog(LogLevel.info, '触屏对焦坐标: ($x, $y)');
    try {
      final resp = await _client.sendCommand(
        PtpOpCode.nikonChangeAfArea,
        params: [x, y],
        priority: CommandPriority.high,
        verboseLog: true,
      );
      if (!resp.isOk) {
        _addLog(
          LogLevel.warn,
          'ChangeAfArea 返回 ${PtpResponseCode.describe(resp.responseCode)}',
        );
      }
      await triggerAutofocus();
    } catch (e) {
      _addLog(LogLevel.error, '触屏对焦异常: $e');
    }
  }

  Future<void> capturePhoto() async {
    if (!_client.isConnected) return;
    try {
      // Prefer Nikon InitiateCaptureRecInMedia (0x9207, param=0xFFFFFFFF -> card)
      final resp = await _client.sendCommand(
        PtpOpCode.nikonInitiateCaptureRecInMedia,
        params: const [0xFFFFFFFF],
        priority: CommandPriority.high,
        timeout: const Duration(seconds: 12),
        verboseLog: true,
      );
      if (resp.isOk) {
        _addLog(LogLevel.info, '快门已触发，照片保存至相机 SD 卡');
        return;
      }
      if (resp.responseCode == PtpResponseCode.operationNotSupported) {
        final fallback = await _client.sendCommand(
          PtpOpCode.initiateCapture,
          params: const [0, 0],
          priority: CommandPriority.high,
          verboseLog: true,
        );
        if (fallback.isOk) {
          _addLog(LogLevel.info, '快门已触发 (标准 PTP)');
          return;
        }
      }
      _addLog(
        LogLevel.error,
        '拍照失败: ${PtpResponseCode.describe(resp.responseCode)}',
      );
    } catch (e) {
      _addLog(LogLevel.error, '触发快门异常: $e');
    }
  }

  Future<void> toggleMovieRecording() async {
    if (!_client.isConnected) return;
    if (!_isRecording) {
      try {
        final resp = await _client.sendCommand(
          PtpOpCode.nikonStartMovieRecInCard,
          priority: CommandPriority.high,
          verboseLog: true,
        );
        if (resp.isOk) {
          _isRecording = true;
          _recordingStartedAt = DateTime.now();
          _recordingDuration = Duration.zero;
          _startRecordingTimer();
          _addLog(LogLevel.info, '开始录像');
          notifyListeners();
        } else {
          _addLog(
            LogLevel.error,
            '开始录像失败: ${PtpResponseCode.describe(resp.responseCode)}（请确认拨杆在视频档）',
          );
        }
      } catch (e) {
        _addLog(LogLevel.error, '开始录像异常: $e');
      }
    } else {
      try {
        final resp = await _client.sendCommand(
          PtpOpCode.nikonStopMovieRecInCard,
          priority: CommandPriority.high,
          verboseLog: true,
        );
        if (resp.isOk) {
          _addLog(LogLevel.info, '已停止录像');
        } else {
          _addLog(
            LogLevel.warn,
            '停止录像返回: ${PtpResponseCode.describe(resp.responseCode)}',
          );
        }
      } catch (e) {
        _addLog(LogLevel.error, '停止录像异常: $e');
      } finally {
        _stopRecordingTimer();
        _isRecording = false;
        notifyListeners();
      }
    }
  }

  void _startRecordingTimer() {
    _recordingTimer?.cancel();
    _recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final started = _recordingStartedAt;
      if (started != null) {
        _recordingDuration = DateTime.now().difference(started);
        notifyListeners();
      }
    });
  }

  void _stopRecordingTimer() {
    _recordingTimer?.cancel();
    _recordingTimer = null;
    _recordingDuration = Duration.zero;
  }

  Future<void> loadGallery() async {
    if (!_client.isConnected) return;
    _thumbLoadCancelled = true;
    _isLoadingGallery = true;
    _photos = [];
    _allHandlesDesc = [];
    _loadedHandleCount = 0;
    notifyListeners();

    try {
      final storageResp = await _client.sendCommand(
        PtpOpCode.getStorageIDs,
        priority: CommandPriority.low,
        verboseLog: true,
      );
      if (!storageResp.isOk || storageResp.data.isEmpty) {
        throw PtpipException('读取存储卡列表失败', code: storageResp.responseCode);
      }
      final storageIds = PtpipCodec.parseUint32ArrayDataset(storageResp.data);
      _addLog(LogLevel.info, '发现存储卡: ${storageIds.map((e) => '0x${e.toRadixString(16)}').join(', ')}');

      final handles = <int>[];
      for (final sid in storageIds) {
        final hResp = await _client.sendCommand(
          PtpOpCode.getObjectHandles,
          params: [sid, 0x00000000, 0x00000000],
          priority: CommandPriority.low,
          timeout: const Duration(seconds: 15),
          verboseLog: true,
        );
        if (hResp.isOk && hResp.data.isNotEmpty) {
          handles.addAll(PtpipCodec.parseUint32ArrayDataset(hResp.data));
        }
      }

      // Newest handles usually appear last; reverse for newest-first UX
      _allHandlesDesc = handles.reversed.toList();
      final pageItems = await _fetchNextHandlePage();
      _photos = pageItems;
      _addLog(
        LogLevel.info,
        '相册加载完成：共 ${_allHandlesDesc.length} 项，已显示前 ${pageItems.length} 项',
      );
      _isLoadingGallery = false;
      notifyListeners();

      // Sequentially load thumbnails in background
      _thumbLoadCancelled = false;
      unawaited(_loadThumbnailsSequentially(startIndex: 0));
    } catch (e) {
      _isLoadingGallery = false;
      _addLog(LogLevel.error, '加载相册失败: $e');
      notifyListeners();
    }
  }

  Future<void> loadMoreGallery() async {
    if (!_client.isConnected || _isLoadingMoreGallery || !hasMorePhotos) return;
    _isLoadingMoreGallery = true;
    final startIdx = _photos.length;
    notifyListeners();
    try {
      final pageItems = await _fetchNextHandlePage();
      _photos = [..._photos, ...pageItems];
      _isLoadingMoreGallery = false;
      notifyListeners();
      _thumbLoadCancelled = false;
      unawaited(_loadThumbnailsSequentially(startIndex: startIdx));
    } catch (e) {
      _isLoadingMoreGallery = false;
      _addLog(LogLevel.error, '加载更多照片失败: $e');
      notifyListeners();
    }
  }

  Future<List<PhotoItem>> _fetchNextHandlePage() async {
    final end = (_loadedHandleCount + _galleryPageSize).clamp(0, _allHandlesDesc.length);
    final batch = _allHandlesDesc.sublist(_loadedHandleCount, end);
    _loadedHandleCount = end;

    final items = <PhotoItem>[];
    for (final handle in batch) {
      final infoResp = await _client.sendCommand(
        PtpOpCode.getObjectInfo,
        params: [handle],
        priority: CommandPriority.low,
        timeout: const Duration(seconds: 6),
      );
      if (!infoResp.isOk || infoResp.data.isEmpty) continue;
      try {
        final item = PtpipCodec.parseObjectInfo(handle, infoResp.data);
        if (item.objectFormat == PtpObjectFormat.association) continue;
        items.add(item);
      } catch (e) {
        _addLog(LogLevel.warn, '解析 ObjectInfo(0x${handle.toRadixString(16)}) 失败: $e');
      }
    }
    return items;
  }

  Future<void> _loadThumbnailsSequentially({int startIndex = 0}) async {
    for (var i = startIndex; i < _photos.length; i++) {
      if (_thumbLoadCancelled || !_client.isConnected) return;
      final item = _photos[i];
      if (item.thumbnail != null || item.thumbSize == 0) continue;

      try {
        final resp = await _client.sendCommand(
          PtpOpCode.getThumb,
          params: [item.handle],
          priority: CommandPriority.low,
          timeout: const Duration(seconds: 6),
        );
        if (_thumbLoadCancelled) return;
        if (resp.isOk && resp.data.isNotEmpty) {
          _photos[i] = _photos[i].copyWith(thumbnail: resp.data);
          notifyListeners();
        }
      } catch (e) {
        _addLog(LogLevel.warn, '加载缩略图 ${item.filename} 失败: $e');
      }
    }
  }

  /// Streams a full object to disk using single-roundtrip `GetObject (0x1009)`
  /// for maximum Wi-Fi throughput, falling back to 2MB chunked `GetPartialObject`
  /// only if the camera rejects `GetObject`.
  Future<File?> downloadMediaToFile(PhotoItem item) async {
    if (!_client.isConnected) return null;
    _isDownloading = true;
    _downloadProgress = 0.0;
    _downloadSpeedMBps = 0.0;
    _downloadStatus = '正在下载 ${item.filename}...';
    notifyListeners();

    final prevThumbCancelled = _thumbLoadCancelled;
    _thumbLoadCancelled = true;
    IOSink? sink;
    final writeBuf = BytesBuilder(copy: false);

    void flushWriteBuf(IOSink target, {bool force = false}) {
      if (writeBuf.length >= _writeBufferThreshold || (force && writeBuf.length > 0)) {
        target.add(writeBuf.takeBytes());
      }
    }

    try {
      final dir = _tempDirProvider != null
          ? await _tempDirProvider()
          : await getTemporaryDirectory();
      final saveDir = Directory('${dir.path}${Platform.pathSeparator}z30_downloads');
      if (!saveDir.existsSync()) {
        saveDir.createSync(recursive: true);
      }
      final file = File('${saveDir.path}${Platform.pathSeparator}${item.filename}');
      sink = file.openWrite();

      final totalSize = item.compressedSize;
      final startedAt = DateTime.now();
      var lastUiNotify = DateTime.fromMillisecondsSinceEpoch(0);
      var downloaded = 0;

      void recordChunk(Uint8List chunk) {
        writeBuf.add(chunk);
        final activeSink = sink;
        if (activeSink != null) {
          flushWriteBuf(activeSink);
        }
        downloaded += chunk.length;
        final now = DateTime.now();
        if (now.difference(lastUiNotify).inMilliseconds >= 100 ||
            (totalSize > 0 && downloaded >= totalSize)) {
          lastUiNotify = now;
          final elapsedSec = now.difference(startedAt).inMilliseconds / 1000.0;
          _downloadSpeedMBps = elapsedSec > 0.05
              ? (downloaded / (1024 * 1024)) / elapsedSec
              : 0.0;
          if (totalSize > 0) {
            _downloadProgress = (downloaded / totalSize).clamp(0.0, 1.0);
            _downloadStatus =
                '${item.filename} · ${(_downloadProgress * 100).toStringAsFixed(0)}% · ${_downloadSpeedMBps.toStringAsFixed(1)} MB/s';
          } else {
            _downloadStatus =
                '${item.filename} · ${(downloaded / (1024 * 1024)).toStringAsFixed(1)} MB · ${_downloadSpeedMBps.toStringAsFixed(1)} MB/s';
          }
          notifyListeners();
        }
      }

      // Fast path: single streaming GetObject (eliminates chunk roundtrip overhead)
      var usePartialFallback = false;
      final getObjResp = await _client.sendCommand(
        PtpOpCode.getObject,
        params: [item.handle],
        onDataChunk: recordChunk,
        priority: CommandPriority.low,
        timeout: const Duration(seconds: 90),
      );

      if (getObjResp.responseCode == PtpResponseCode.operationNotSupported ||
          getObjResp.responseCode == PtpResponseCode.parameterNotSupported ||
          (getObjResp.isOk && totalSize > 0 && downloaded == 0)) {
        usePartialFallback = true;
      } else if (!getObjResp.isOk) {
        throw PtpipException(
          '下载 ${item.filename} 失败',
          code: getObjResp.responseCode,
        );
      }

      if (usePartialFallback && totalSize > 0) {
        writeBuf.clear();
        await sink.close();
        sink = file.openWrite();
        downloaded = 0;
        _addLog(LogLevel.warn, '回退 2MB 分块下载模式: ${item.filename}');
        while (downloaded < totalSize) {
          final remaining = totalSize - downloaded;
          final requestLen =
              remaining < _downloadChunkSize ? remaining : _downloadChunkSize;
          final resp = await _client.sendCommand(
            PtpOpCode.getPartialObject,
            params: [item.handle, downloaded, requestLen],
            onDataChunk: recordChunk,
            priority: CommandPriority.low,
            timeout: const Duration(seconds: 30),
          );
          if (!resp.isOk) {
            throw PtpipException(
              '分块下载 ${item.filename} 失败',
              code: resp.responseCode,
            );
          }
          if (requestLen > 0 && downloaded == 0) {
            throw const PtpipException('相机未返回文件数据');
          }
        }
      }

      flushWriteBuf(sink, force: true);
      await sink.flush();
      await sink.close();
      sink = null;

      final elapsedSec =
          DateTime.now().difference(startedAt).inMilliseconds / 1000.0;
      final avgSpeed = elapsedSec > 0.05
          ? (downloaded / (1024 * 1024)) / elapsedSec
          : 0.0;
      _downloadSpeedMBps = avgSpeed;

      final idx = _photos.indexWhere((e) => e.handle == item.handle);
      if (idx != -1) {
        _photos[idx] = _photos[idx].copyWith(
          isDownloaded: true,
          localPath: file.path,
        );
      }
      _addLog(
        LogLevel.info,
        '下载完成: ${item.filename} (${(downloaded / 1024).toStringAsFixed(0)} KB, ${avgSpeed.toStringAsFixed(2)} MB/s)',
      );
      _downloadProgress = 1.0;
      _downloadStatus = '${item.filename} 下载完成 (${avgSpeed.toStringAsFixed(1)} MB/s)';
      return file;
    } catch (e) {
      await sink?.close();
      _addLog(LogLevel.error, '下载 ${item.filename} 失败: $e');
      _downloadStatus = '下载失败: $e';
      return null;
    } finally {
      _isDownloading = false;
      _thumbLoadCancelled = prevThumbCancelled;
      notifyListeners();
    }
  }

  /// Fetches Nikon's embedded ~2MP high-res JPEG preview via `GetLargeThumb (0x90C4)`.
  /// Transfers in ~0.3-0.5s even over 2.4GHz Wi-Fi and works for both JPG and NEF RAW.
  /// Automatically falls back to full `downloadMediaToFile` for videos or unsupported firmware.
  Future<File?> downloadFastPreviewToFile(PhotoItem item) async {
    if (!_client.isConnected) return null;
    if (item.kind == MediaKind.video || item.kind == MediaKind.other) {
      return downloadMediaToFile(item);
    }

    _isDownloading = true;
    _downloadProgress = 0.0;
    _downloadSpeedMBps = 0.0;
    _downloadStatus = '正在极速提取 ${item.filename} (2MP)...';
    notifyListeners();

    final prevThumbCancelled = _thumbLoadCancelled;
    _thumbLoadCancelled = true;
    final startedAt = DateTime.now();

    try {
      final resp = await _client.sendCommand(
        PtpOpCode.nikonGetLargeThumb,
        params: [item.handle],
        priority: CommandPriority.low,
        timeout: const Duration(seconds: 15),
        verboseLog: true,
      );

      if (!resp.isOk || resp.data.length < 16) {
        _addLog(
          LogLevel.warn,
          'GetLargeThumb 不可用 (${PtpResponseCode.describe(resp.responseCode)})，自动回退下载原图',
        );
        _isDownloading = false;
        _thumbLoadCancelled = prevThumbCancelled;
        notifyListeners();
        return await downloadMediaToFile(item);
      }

      final dir = _tempDirProvider != null
          ? await _tempDirProvider()
          : await getTemporaryDirectory();
      final saveDir = Directory('${dir.path}${Platform.pathSeparator}z30_downloads');
      if (!saveDir.existsSync()) {
        saveDir.createSync(recursive: true);
      }

      final dotIdx = item.filename.lastIndexOf('.');
      final stem = dotIdx > 0 ? item.filename.substring(0, dotIdx) : item.filename;
      final outFile = File('${saveDir.path}${Platform.pathSeparator}${stem}_2MP.jpg');
      await outFile.writeAsBytes(resp.data, flush: true);

      final elapsedSec =
          DateTime.now().difference(startedAt).inMilliseconds / 1000.0;
      final avgSpeed = elapsedSec > 0.02
          ? (resp.data.length / (1024 * 1024)) / elapsedSec
          : 0.0;
      _downloadSpeedMBps = avgSpeed;
      _downloadProgress = 1.0;
      _downloadStatus =
          '${item.filename} 秒传完成 (${(resp.data.length / 1024).toStringAsFixed(0)} KB, ${elapsedSec.toStringAsFixed(2)}s)';

      final idx = _photos.indexWhere((e) => e.handle == item.handle);
      if (idx != -1) {
        _photos[idx] = _photos[idx].copyWith(
          isDownloaded: true,
          localPath: outFile.path,
        );
      }
      _addLog(LogLevel.info, _downloadStatus);
      return outFile;
    } catch (e) {
      _addLog(LogLevel.error, '秒传 ${item.filename} 失败: $e');
      _downloadStatus = '秒传失败: $e';
      return null;
    } finally {
      _isDownloading = false;
      _thumbLoadCancelled = prevThumbCancelled;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _stopRecordingTimer();
    _thumbLoadCancelled = true;
    liveViewFrameNotifier.dispose();
    unawaited(_client.disconnect(silent: true));
    super.dispose();
  }
}
