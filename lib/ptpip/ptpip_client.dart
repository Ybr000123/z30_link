import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'ptpip_codec.dart';
import 'ptpip_constants.dart';

enum CommandPriority {
  high, // shutter, movie rec, AF, set prop
  normal, // live view frame
  low, // gallery thumbnail / object download
}

class PtpResponse {
  final int responseCode;
  final int transactionId;
  final List<int> params;
  final Uint8List data;
  final int totalDataLength;

  const PtpResponse({
    required this.responseCode,
    required this.transactionId,
    required this.params,
    required this.data,
    required this.totalDataLength,
  });

  bool get isOk => responseCode == PtpResponseCode.ok;
}

class PtpEvent {
  final int eventCode;
  final int transactionId;
  final List<int> params;

  const PtpEvent({
    required this.eventCode,
    required this.transactionId,
    required this.params,
  });
}

class PtpipException implements Exception {
  final String message;
  final int? code;

  const PtpipException(this.message, {this.code});

  @override
  String toString() =>
      code != null ? 'PtpipException($message, code=${PtpResponseCode.describe(code!)})' : 'PtpipException($message)';
}

/// Low-level raw PTP/IP packet frame reader handling TCP fragmentation and
/// coalescing. For large `Data`/`EndData` packets, payload bytes are streamed
/// via callback so 25MB+ NEF files never sit entirely in memory.
class _PacketStreamParser {
  final BytesBuilder _buffer = BytesBuilder(copy: false);
  Uint8List _pending = Uint8List(0);
  int _readOffset = 0;

  // Streaming state for active Data/EndData packet
  int? _streamingType;
  int _streamingRemaining = 0;
  int _streamingTxId = 0;

  final void Function(int type, Uint8List payload) onPacket;
  final void Function(int txId, Uint8List chunk, bool isEnd) onDataChunk;

  _PacketStreamParser({
    required this.onPacket,
    required this.onDataChunk,
  });

  void add(Uint8List chunk) {
    if (chunk.isEmpty) return;
    if (_pending.isEmpty || _readOffset >= _pending.length) {
      _pending = chunk;
      _readOffset = 0;
    } else {
      _buffer.add(Uint8List.sublistView(_pending, _readOffset));
      _buffer.add(chunk);
      _pending = _buffer.takeBytes();
      _readOffset = 0;
    }

    _process();
  }

  void _process() {
    while (true) {
      final avail = _pending.length - _readOffset;
      if (avail <= 0) {
        _pending = Uint8List(0);
        _readOffset = 0;
        return;
      }

      // If currently streaming a Data / EndData body
      if (_streamingType != null) {
        final take = avail < _streamingRemaining ? avail : _streamingRemaining;
        if (take > 0) {
          final slice = Uint8List.sublistView(_pending, _readOffset, _readOffset + take);
          _readOffset += take;
          _streamingRemaining -= take;
          final isEnd = _streamingType == PtpipPacketType.endData &&
              _streamingRemaining == 0;
          onDataChunk(_streamingTxId, slice, isEnd);
        }
        if (_streamingRemaining == 0) {
          _streamingType = null;
        }
        continue;
      }

      // Need at least 8-byte header (length + type)
      if (avail < 8) return;

      final bd = ByteData.sublistView(_pending, _readOffset, _readOffset + 8);
      final packetLen = bd.getUint32(0, Endian.little);
      final packetType = bd.getUint32(4, Endian.little);

      if (packetLen < 8 || packetLen > 256 * 1024 * 1024) {
        throw PtpipException('Invalid PTP/IP packet length: $packetLen');
      }

      // Stream Data (10) and EndData (12) packets incrementally once 12-byte header arrives
      if (packetType == PtpipPacketType.data ||
          packetType == PtpipPacketType.endData) {
        if (avail < 12) return;
        final txBd = ByteData.sublistView(_pending, _readOffset + 8, _readOffset + 12);
        final txId = txBd.getUint32(0, Endian.little);
        final bodyLen = packetLen - 12;
        _readOffset += 12;
        if (bodyLen == 0) {
          if (packetType == PtpipPacketType.endData) {
            onDataChunk(txId, Uint8List(0), true);
          }
          continue;
        }
        _streamingType = packetType;
        _streamingTxId = txId;
        _streamingRemaining = bodyLen;
        continue;
      }

      // Regular control packet: wait until entire packet is buffered
      if (avail < packetLen) return;
      final payload = Uint8List.fromList(
        Uint8List.sublistView(_pending, _readOffset + 8, _readOffset + packetLen),
      );
      _readOffset += packetLen;
      onPacket(packetType, payload);
    }
  }
}

class _QueuedCommand {
  final CommandPriority priority;
  final int sequence;
  final Future<void> Function() run;

  _QueuedCommand({
    required this.priority,
    required this.sequence,
    required this.run,
  });
}

class _ActiveTransaction {
  static const int _maxPreallocBytes = 4 * 1024 * 1024; // 4 MB cap for LiveView/control datasets

  final int transactionId;
  final Completer<PtpResponse> completer = Completer<PtpResponse>();
  final void Function(Uint8List chunk)? onDataChunk;
  final BytesBuilder dataBuilder = BytesBuilder(copy: false);
  Uint8List? _prealloc;
  int _preallocOffset = 0;
  int totalDataLength = 0;

  _ActiveTransaction({
    required this.transactionId,
    this.onDataChunk,
  });

  void prepareSize(int length) {
    totalDataLength = length;
    if (onDataChunk == null && length > 0 && length <= _maxPreallocBytes) {
      _prealloc = Uint8List(length);
      _preallocOffset = 0;
    }
  }

  void appendChunk(Uint8List chunk) {
    if (chunk.isEmpty) return;
    final sink = onDataChunk;
    if (sink != null) {
      sink(chunk);
      return;
    }
    final buf = _prealloc;
    if (buf != null && _preallocOffset + chunk.length <= buf.length) {
      buf.setRange(_preallocOffset, _preallocOffset + chunk.length, chunk);
      _preallocOffset += chunk.length;
    } else {
      if (buf != null) {
        if (_preallocOffset > 0) {
          dataBuilder.add(Uint8List.sublistView(buf, 0, _preallocOffset));
        }
        _prealloc = null;
      }
      dataBuilder.add(chunk);
    }
  }

  Uint8List takeData() {
    if (onDataChunk != null) return Uint8List(0);
    final buf = _prealloc;
    if (buf != null) {
      _prealloc = null;
      return _preallocOffset == buf.length
          ? buf
          : Uint8List.sublistView(buf, 0, _preallocOffset);
    }
    return dataBuilder.takeBytes();
  }
}

/// Pure Dart PTP/IP dual-channel client with priority command serialization
/// and automatic Wi-Fi source-interface binding for iOS stability.
class PtpipClient {
  static const int defaultPort = 15740;
  static const List<int> defaultGuid = [
    0x5A, 0x33, 0x30, 0x4C, 0x69, 0x6E, 0x6B, 0x00,
    0x49, 0x4F, 0x53, 0x00, 0x01, 0x00, 0x00, 0x01,
  ];

  void Function(String message, {bool isTx, bool isRx, bool isError, bool isWarn})? onLog;
  void Function(PtpEvent event)? onEvent;
  void Function(Object? error)? onDisconnected;

  Socket? _cmdSocket;
  Socket? _evtSocket;
  StreamSubscription<Uint8List>? _cmdSub;
  StreamSubscription<Uint8List>? _evtSub;
  _PacketStreamParser? _cmdParser;
  _PacketStreamParser? _evtParser;

  Completer<({int type, Uint8List payload})>? _initWaiter;
  _ActiveTransaction? _activeTx;
  int _nextTransactionId = 1;
  int _nextSequence = 1;
  bool _isConnected = false;
  bool _isClosing = false;
  bool _queueRunning = false;
  final List<_QueuedCommand> _queue = [];

  String? boundLocalIp;
  String? cameraName;
  int? connectionNumber;

  PtpipClient({
    this.onLog,
    this.onEvent,
    this.onDisconnected,
  });

  bool get isConnected => _isConnected;

  void _log(String msg, {bool isTx = false, bool isRx = false, bool isError = false, bool isWarn = false}) {
    onLog?.call(msg, isTx: isTx, isRx: isRx, isError: isError, isWarn: isWarn);
  }

  /// Picks the best local IPv4 source address to bind the TCP socket to.
  /// On iOS, binding to `en0` / same subnet as the camera prevents iOS from
  /// routing traffic over cellular when the camera Wi-Fi has no internet.
  Future<InternetAddress?> resolveSourceAddress(String targetHost) async {
    final targetAddr = InternetAddress.tryParse(targetHost);
    if (targetAddr != null && targetAddr.isLoopback) {
      return null; // Never bind a non-loopback address for localhost tests
    }

    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );

      final targetParts = targetHost.split('.');
      final targetPrefix = targetParts.length == 4
          ? '${targetParts[0]}.${targetParts[1]}.${targetParts[2]}.'
          : null;

      InternetAddress? sameSubnet;
      InternetAddress? en0;
      InternetAddress? wifiNamed;

      for (final iface in interfaces) {
        final lowerName = iface.name.toLowerCase();
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('169.254.')) continue; // link-local fallback
          if (targetPrefix != null && ip.startsWith(targetPrefix)) {
            sameSubnet ??= addr;
          }
          if (lowerName == 'en0') {
            en0 ??= addr;
          }
          if (lowerName.contains('wi-fi') ||
              lowerName.contains('wlan') ||
              lowerName.contains('wireless')) {
            wifiNamed ??= addr;
          }
        }
      }

      return sameSubnet ?? en0 ?? wifiNamed;
    } catch (e) {
      _log('枚举本地网卡失败（将使用系统默认路由）: $e', isWarn: true);
      return null;
    }
  }

  Future<void> connect({
    required String host,
    int port = defaultPort,
    String clientName = 'Z30Link',
    List<int> guid = defaultGuid,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    await disconnect(silent: true);
    _isClosing = false;
    _nextTransactionId = 1;

    final sourceAddr = await resolveSourceAddress(host);
    boundLocalIp = sourceAddr?.address;
    if (boundLocalIp != null) {
      _log('绑定本地网卡 IP: $boundLocalIp -> $host:$port');
    } else {
      _log('连接目标: $host:$port (系统默认路由)');
    }

    // 1. Command channel
    _cmdSocket = await Socket.connect(
      host,
      port,
      sourceAddress: sourceAddr,
      timeout: timeout,
    );
    _cmdSocket!.setOption(SocketOption.tcpNoDelay, true);

    _cmdParser = _PacketStreamParser(
      onPacket: _handleCmdPacket,
      onDataChunk: _handleCmdDataChunk,
    );
    _cmdSub = _cmdSocket!.listen(
      (chunk) {
        try {
          _cmdParser?.add(chunk);
        } catch (e) {
          _log('命令通道解析异常: $e', isError: true);
          _handleSocketDropped(e);
        }
      },
      onError: (Object err) => _handleSocketDropped(err),
      onDone: () => _handleSocketDropped(null),
      cancelOnError: false,
    );

    final initAckWaiter = Completer<({int type, Uint8List payload})>();
    _initWaiter = initAckWaiter;
    final initReq = PtpipCodec.buildInitCommandRequest(
      guid: guid,
      friendlyName: clientName,
    );
    _cmdSocket!.add(initReq);
    _log('发送 InitCommandRequest ($clientName)', isTx: true);

    final cmdAck = await initAckWaiter.future.timeout(timeout);
    _initWaiter = null;

    if (cmdAck.type == PtpipPacketType.initFail) {
      final reason = cmdAck.payload.length >= 4
          ? PtpReader(cmdAck.payload).readUint32()
          : 0;
      throw PtpipException('相机拒绝 InitCommand (reason=0x${reason.toRadixString(16)})');
    }
    if (cmdAck.type != PtpipPacketType.initCommandAck) {
      throw PtpipException('意外的握手响应类型: ${cmdAck.type}');
    }

    final ackReader = PtpReader(cmdAck.payload);
    final connNum = ackReader.readUint32();
    ackReader.skip(16); // camera GUID
    final camName = ackReader.remaining >= 2 ? ackReader.readNullTerminatedUtf16Le() : '';
    connectionNumber = connNum;
    cameraName = camName;
    _log('收到 InitCommandAck: conn=#$connNum, camera="$camName"', isRx: true);

    // 2. Event channel
    _evtSocket = await Socket.connect(
      host,
      port,
      sourceAddress: sourceAddr,
      timeout: timeout,
    );
    _evtSocket!.setOption(SocketOption.tcpNoDelay, true);

    _evtParser = _PacketStreamParser(
      onPacket: _handleEvtPacket,
      onDataChunk: (_, _, _) {},
    );
    _evtSub = _evtSocket!.listen(
      (chunk) {
        try {
          _evtParser?.add(chunk);
        } catch (e) {
          _log('事件通道解析异常: $e', isError: true);
        }
      },
      onError: (Object err) => _log('事件通道错误: $err', isWarn: true),
      onDone: () {
        if (!_isClosing && _isConnected) {
          _log('事件通道已关闭', isWarn: true);
        }
      },
      cancelOnError: false,
    );

    final evtAckWaiter = Completer<({int type, Uint8List payload})>();
    _initWaiter = evtAckWaiter;
    _evtSocket!.add(PtpipCodec.buildInitEventRequest(connNum));
    _log('发送 InitEventRequest (conn=#$connNum)', isTx: true);

    final evtAck = await evtAckWaiter.future.timeout(timeout);
    _initWaiter = null;

    if (evtAck.type != PtpipPacketType.initEventAck) {
      throw PtpipException('事件通道握手失败，响应类型: ${evtAck.type}');
    }
    _log('收到 InitEventAck，双通道建立成功', isRx: true);
    _isConnected = true;
  }

  void _handleCmdPacket(int type, Uint8List payload) {
    final waiter = _initWaiter;
    if (waiter != null &&
        !waiter.isCompleted &&
        (type == PtpipPacketType.initCommandAck || type == PtpipPacketType.initFail)) {
      waiter.complete((type: type, payload: payload));
      return;
    }

    switch (type) {
      case PtpipPacketType.probeRequest:
        _evtSocket?.add(PtpipCodec.buildProbeResponse());
        return;

      case PtpipPacketType.startData:
        final tx = _activeTx;
        if (tx != null && payload.length >= 12) {
          final r = PtpReader(payload);
          final txId = r.readUint32();
          final totalLen = r.readUint64();
          if (txId == tx.transactionId) {
            tx.prepareSize(totalLen);
          }
        }
        return;

      case PtpipPacketType.cmdResponse:
        final tx = _activeTx;
        if (tx != null && payload.length >= 6) {
          final r = PtpReader(payload);
          final respCode = r.readUint16();
          final txId = r.readUint32();
          final params = <int>[];
          while (r.remaining >= 4) {
            params.add(r.readUint32());
          }
          if (txId == tx.transactionId || txId == 0) {
            _activeTx = null;
            final data = tx.takeData();
            if (!tx.completer.isCompleted) {
              tx.completer.complete(
                PtpResponse(
                  responseCode: respCode,
                  transactionId: txId,
                  params: params,
                  data: data,
                  totalDataLength: tx.totalDataLength > 0 ? tx.totalDataLength : data.length,
                ),
              );
            }
          }
        }
        return;

      default:
        _log('收到未处理命令包 type=$type len=${payload.length}', isWarn: true);
    }
  }

  void _handleCmdDataChunk(int txId, Uint8List chunk, bool isEnd) {
    final tx = _activeTx;
    if (tx == null) return;
    if (txId != tx.transactionId && txId != 0) return;
    tx.appendChunk(chunk);
  }

  void _handleEvtPacket(int type, Uint8List payload) {
    final waiter = _initWaiter;
    if (waiter != null &&
        !waiter.isCompleted &&
        (type == PtpipPacketType.initEventAck || type == PtpipPacketType.initFail)) {
      waiter.complete((type: type, payload: payload));
      return;
    }

    switch (type) {
      case PtpipPacketType.probeRequest:
        _evtSocket?.add(PtpipCodec.buildProbeResponse());
        return;

      case PtpipPacketType.event:
        if (payload.length >= 6) {
          final r = PtpReader(payload);
          final code = r.readUint16();
          final txId = r.readUint32();
          final params = <int>[];
          while (r.remaining >= 4) {
            params.add(r.readUint32());
          }
          onEvent?.call(PtpEvent(eventCode: code, transactionId: txId, params: params));
        }
        return;

      default:
        return;
    }
  }

  void _handleSocketDropped(Object? error) {
    if (_isClosing) return;
    final wasConnected = _isConnected;
    _isConnected = false;

    final tx = _activeTx;
    _activeTx = null;
    if (tx != null && !tx.completer.isCompleted) {
      tx.completer.completeError(
        PtpipException(error != null ? '连接中断: $error' : '相机断开连接'),
      );
    }

    final waiter = _initWaiter;
    _initWaiter = null;
    if (waiter != null && !waiter.isCompleted) {
      waiter.completeError(
        PtpipException(error != null ? '握手中断: $error' : '握手阶段连接断开'),
      );
    }

    if (wasConnected) {
      _log(error != null ? '连接断开: $error' : '连接已断开', isError: true);
      onDisconnected?.call(error);
    }
  }

  /// Sends a PTP operation through the priority-serialized command queue.
  Future<PtpResponse> sendCommand(
    int opCode, {
    List<int> params = const [],
    Uint8List? dataOut,
    void Function(Uint8List chunk)? onDataChunk,
    CommandPriority priority = CommandPriority.high,
    Duration timeout = const Duration(seconds: 8),
    bool retryOnBusy = true,
    bool verboseLog = false,
  }) {
    if (!_isConnected || _cmdSocket == null) {
      return Future.error(const PtpipException('尚未连接到相机'));
    }

    final resultCompleter = Completer<PtpResponse>();
    final entry = _QueuedCommand(
      priority: priority,
      sequence: _nextSequence++,
      run: () async {
        try {
          final resp = await _executeWithBusyRetry(
            opCode: opCode,
            params: params,
            dataOut: dataOut,
            onDataChunk: onDataChunk,
            timeout: timeout,
            retryOnBusy: retryOnBusy,
            verboseLog: verboseLog,
          );
          if (!resultCompleter.isCompleted) {
            resultCompleter.complete(resp);
          }
        } catch (e, st) {
          if (!resultCompleter.isCompleted) {
            resultCompleter.completeError(e, st);
          }
        }
      },
    );

    _queue.add(entry);
    _queue.sort((a, b) {
      final p = a.priority.index.compareTo(b.priority.index);
      if (p != 0) return p;
      return a.sequence.compareTo(b.sequence);
    });
    _drainQueue();
    return resultCompleter.future;
  }

  Future<void> _drainQueue() async {
    if (_queueRunning) return;
    _queueRunning = true;
    try {
      while (_queue.isNotEmpty) {
        final cmd = _queue.removeAt(0);
        await cmd.run();
      }
    } finally {
      _queueRunning = false;
    }
  }

  Future<PtpResponse> _executeWithBusyRetry({
    required int opCode,
    required List<int> params,
    Uint8List? dataOut,
    void Function(Uint8List chunk)? onDataChunk,
    required Duration timeout,
    required bool retryOnBusy,
    required bool verboseLog,
  }) async {
    const maxAttempts = 4;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      final resp = await _sendRawTransaction(
        opCode: opCode,
        params: params,
        dataOut: dataOut,
        onDataChunk: onDataChunk,
        timeout: timeout,
        verboseLog: verboseLog,
      );

      if (resp.responseCode == PtpResponseCode.deviceBusy &&
          retryOnBusy &&
          attempt < maxAttempts &&
          opCode != PtpOpCode.nikonDeviceReady) {
        _log('相机忙 (0x2019)，等待重试 #$attempt', isWarn: true);
        await Future<void>.delayed(Duration(milliseconds: 150 * attempt));
        try {
          await _sendRawTransaction(
            opCode: PtpOpCode.nikonDeviceReady,
            timeout: const Duration(seconds: 2),
          );
        } catch (_) {
          // Ignore DeviceReady error and retry original command
        }
        continue;
      }

      return resp;
    }
    throw const PtpipException('命令多次重试后仍处于忙状态');
  }

  Future<PtpResponse> _sendRawTransaction({
    required int opCode,
    List<int> params = const [],
    Uint8List? dataOut,
    void Function(Uint8List chunk)? onDataChunk,
    required Duration timeout,
    bool verboseLog = false,
  }) async {
    final socket = _cmdSocket;
    if (!_isConnected || socket == null) {
      throw const PtpipException('连接已关闭');
    }

    final txId = _nextTransactionId++;
    final tx = _ActiveTransaction(
      transactionId: txId,
      onDataChunk: onDataChunk,
    );
    _activeTx = tx;

    final phase = dataOut != null ? PtpipDataPhase.out : PtpipDataPhase.noDataOrIn;
    final reqPacket = PtpipCodec.buildCmdRequest(
      dataPhaseInfo: phase,
      opCode: opCode,
      transactionId: txId,
      params: params,
    );

    if (verboseLog) {
      _log(
        'CMD 0x${opCode.toRadixString(16).toUpperCase().padLeft(4, '0')} tx=$txId params=$params',
        isTx: true,
      );
    }

    socket.add(reqPacket);
    if (dataOut != null) {
      socket.add(
        PtpipCodec.buildStartDataPacket(
          transactionId: txId,
          totalDataLength: dataOut.length,
        ),
      );
      socket.add(
        PtpipCodec.buildEndDataPacket(
          transactionId: txId,
          data: dataOut,
        ),
      );
    }

    try {
      final resp = await tx.completer.future.timeout(timeout);
      if (verboseLog) {
        _log(
          'RSP ${PtpResponseCode.describe(resp.responseCode)} tx=$txId bytes=${resp.totalDataLength}',
          isRx: true,
        );
      }
      return resp;
    } on TimeoutException {
      if (_activeTx == tx) _activeTx = null;
      throw PtpipException(
        '指令 0x${opCode.toRadixString(16).toUpperCase()} 超时 (${timeout.inSeconds}s)',
      );
    }
  }

  Future<void> disconnect({bool silent = false}) async {
    _isClosing = true;
    _isConnected = false;

    final tx = _activeTx;
    _activeTx = null;
    if (tx != null && !tx.completer.isCompleted) {
      tx.completer.completeError(const PtpipException('连接已主动断开'));
    }
    _queue.clear();

    final cmdSub = _cmdSub;
    final evtSub = _evtSub;
    _cmdSub = null;
    _evtSub = null;
    await cmdSub?.cancel();
    await evtSub?.cancel();

    final cmdSock = _cmdSocket;
    final evtSock = _evtSocket;
    _cmdSocket = null;
    _evtSocket = null;
    try {
      cmdSock?.destroy();
    } catch (_) {}
    try {
      evtSock?.destroy();
    } catch (_) {}

    if (!silent) {
      _log('已断开连接');
    }
  }
}
