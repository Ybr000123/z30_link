import 'dart:typed_data';

enum ConnectionPhase {
  disconnected,
  connecting,
  connected,
  reconnecting,
  error,
}

enum LogLevel {
  info,
  tx,
  rx,
  warn,
  error,
}

class LogEntry {
  final DateTime timestamp;
  final LogLevel level;
  final String message;

  const LogEntry({
    required this.timestamp,
    required this.level,
    required this.message,
  });

  String get levelTag {
    switch (level) {
      case LogLevel.info:
        return 'INFO';
      case LogLevel.tx:
        return 'TX';
      case LogLevel.rx:
        return 'RX';
      case LogLevel.warn:
        return 'WARN';
      case LogLevel.error:
        return 'ERR';
    }
  }

  String toFormattedLine() {
    final hh = timestamp.hour.toString().padLeft(2, '0');
    final mm = timestamp.minute.toString().padLeft(2, '0');
    final ss = timestamp.second.toString().padLeft(2, '0');
    final ms = timestamp.millisecond.toString().padLeft(3, '0');
    return '[$hh:$mm:$ss.$ms][$levelTag] $message';
  }
}

class CameraParamOption {
  final Object value;
  final String label;

  const CameraParamOption({
    required this.value,
    required this.label,
  });
}

class CameraParamInfo {
  final int propCode;
  final String name;
  final int dataType;
  final bool writable;
  final Object currentValue;
  final String displayValue;
  final List<CameraParamOption> options;

  const CameraParamInfo({
    required this.propCode,
    required this.name,
    required this.dataType,
    required this.writable,
    required this.currentValue,
    required this.displayValue,
    this.options = const [],
  });

  CameraParamInfo copyWith({
    bool? writable,
    Object? currentValue,
    String? displayValue,
    List<CameraParamOption>? options,
  }) {
    return CameraParamInfo(
      propCode: propCode,
      name: name,
      dataType: dataType,
      writable: writable ?? this.writable,
      currentValue: currentValue ?? this.currentValue,
      displayValue: displayValue ?? this.displayValue,
      options: options ?? this.options,
    );
  }
}

enum MediaKind {
  jpeg,
  raw,
  video,
  other,
}

class PhotoItem {
  final int handle;
  final String filename;
  final int objectFormat;
  final int compressedSize;
  final int thumbSize;
  final int width;
  final int height;
  final String captureDate;
  final Uint8List? thumbnail;
  final bool isLoadingThumb;
  final bool isDownloaded;
  final String? localPath;

  const PhotoItem({
    required this.handle,
    required this.filename,
    required this.objectFormat,
    required this.compressedSize,
    required this.thumbSize,
    this.width = 0,
    this.height = 0,
    this.captureDate = '',
    this.thumbnail,
    this.isLoadingThumb = false,
    this.isDownloaded = false,
    this.localPath,
  });

  MediaKind get kind {
    final lower = filename.toLowerCase();
    if (lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        objectFormat == 0x3801 ||
        objectFormat == 0x3808) {
      return MediaKind.jpeg;
    }
    if (lower.endsWith('.nef') ||
        lower.endsWith('.nrw') ||
        lower.endsWith('.raw') ||
        objectFormat == 0x3000) {
      return MediaKind.raw;
    }
    if (lower.endsWith('.mov') ||
        lower.endsWith('.mp4') ||
        objectFormat == 0x300D ||
        objectFormat == 0xB982) {
      return MediaKind.video;
    }
    return MediaKind.other;
  }

  String get typeBadge {
    switch (kind) {
      case MediaKind.jpeg:
        return 'JPG';
      case MediaKind.raw:
        return 'RAW';
      case MediaKind.video:
        return 'MOV';
      case MediaKind.other:
        return 'FILE';
    }
  }

  String get formattedSize {
    if (compressedSize <= 0) return '-';
    if (compressedSize < 1024) return '$compressedSize B';
    if (compressedSize < 1024 * 1024) {
      return '${(compressedSize / 1024).toStringAsFixed(0)} KB';
    }
    return '${(compressedSize / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  PhotoItem copyWith({
    Uint8List? thumbnail,
    bool? isLoadingThumb,
    bool? isDownloaded,
    String? localPath,
  }) {
    return PhotoItem(
      handle: handle,
      filename: filename,
      objectFormat: objectFormat,
      compressedSize: compressedSize,
      thumbSize: thumbSize,
      width: width,
      height: height,
      captureDate: captureDate,
      thumbnail: thumbnail ?? this.thumbnail,
      isLoadingThumb: isLoadingThumb ?? this.isLoadingThumb,
      isDownloaded: isDownloaded ?? this.isDownloaded,
      localPath: localPath ?? this.localPath,
    );
  }
}

class CameraDeviceSummary {
  final String manufacturer;
  final String model;
  final String deviceVersion;
  final String serialNumber;
  final Set<int> operationsSupported;
  final Set<int> devicePropsSupported;

  const CameraDeviceSummary({
    required this.manufacturer,
    required this.model,
    required this.deviceVersion,
    required this.serialNumber,
    required this.operationsSupported,
    required this.devicePropsSupported,
  });

  bool supportsOp(int opCode) => operationsSupported.contains(opCode);
  bool supportsProp(int propCode) => devicePropsSupported.contains(propCode);
}
