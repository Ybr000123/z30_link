import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:z30_link/ptpip/nikon_z30_controller.dart';
import 'package:z30_link/ptpip/ptpip_codec.dart';
import 'package:z30_link/ptpip/ptpip_constants.dart';
import 'package:z30_link/ui/widgets/histogram_overlay.dart';

/// Tiny valid JPEG-like header payload for LiveView extraction test.
Uint8List _makeFakeJpeg(int bodyLen) {
  final out = BytesBuilder();
  out.add([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);
  out.add(List<int>.filled(bodyLen, 0x42));
  out.add([0xFF, 0xD9]);
  return out.toBytes();
}

/// Minimal mock Nikon Z30 PTP/IP server on loopback for end-to-end tests.
class MockNikonZ30Server {
  late final ServerSocket _server;
  int get port => _server.port;

  final List<Socket> _sockets = [];
  int currentIso = 400;
  int currentLiveViewSize = 2;
  int currentLiveViewCompression = 0;
  final Uint8List fakeJpeg = _makeFakeJpeg(64);
  final Uint8List fakeLargeThumb = _makeFakeJpeg(512);
  final Uint8List fakePhotoData = Uint8List.fromList(
    List<int>.generate(1200 * 1024, (i) => i & 0xFF), // 1.2 MB -> triggers 3 partial chunks
  );
  bool receivedProbeResponse = false;
  bool liveViewStarted = false;
  bool photoCaptured = false;
  bool movieStarted = false;
  bool movieStopped = false;
  int lastAfX = -1;
  int lastAfY = -1;

  Future<void> start() async {
    _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen(_handleSocket);
  }

  void _handleSocket(Socket socket) {
    _sockets.add(socket);
    final buf = BytesBuilder(copy: false);
    Uint8List pending = Uint8List(0);
    int offset = 0;

    // Pending Data-Out state for SetDevicePropValue
    int? pendingOutOp;
    List<int> pendingOutParams = const [];
    int pendingOutTx = 0;
    final outData = BytesBuilder(copy: false);

    socket.listen((chunk) {
      if (pending.isEmpty || offset >= pending.length) {
        pending = chunk;
        offset = 0;
      } else {
        buf.add(Uint8List.sublistView(pending, offset));
        buf.add(chunk);
        pending = buf.takeBytes();
        offset = 0;
      }

      while (pending.length - offset >= 8) {
        final bd = ByteData.sublistView(pending, offset, offset + 8);
        final len = bd.getUint32(0, Endian.little);
        final type = bd.getUint32(4, Endian.little);
        if (pending.length - offset < len) break;

        final payload = Uint8List.fromList(
          Uint8List.sublistView(pending, offset + 8, offset + len),
        );
        offset += len;

        if (type == PtpipPacketType.initCommandRequest) {
          final ack = PtpWriter()
            ..writeUint32(7) // connection number
            ..writeBytes(List<int>.filled(16, 0xAA))
            ..writeNullTerminatedUtf16Le('NIKON Z30');
          socket.add(PtpipCodec.wrapPacket(PtpipPacketType.initCommandAck, ack.toBytes()));
        } else if (type == PtpipPacketType.initEventRequest) {
          socket.add(PtpipCodec.wrapPacket(PtpipPacketType.initEventAck, Uint8List(0)));
          // Immediately send a ProbeRequest to verify keepalive response
          socket.add(PtpipCodec.wrapPacket(PtpipPacketType.probeRequest, Uint8List(0)));
        } else if (type == PtpipPacketType.probeResponse) {
          receivedProbeResponse = true;
        } else if (type == PtpipPacketType.startData) {
          outData.clear();
        } else if (type == PtpipPacketType.endData) {
          final r = PtpReader(payload);
          final txId = r.readUint32();
          outData.add(r.readBytes(r.remaining));
          if (pendingOutOp == PtpOpCode.setDevicePropValue && pendingOutParams.isNotEmpty) {
            final prop = pendingOutParams.first;
            final dr = PtpReader(outData.toBytes());
            if (prop == PtpPropCode.exposureIndex) {
              currentIso = dr.readUint16();
              _sendResponse(socket, PtpResponseCode.ok, pendingOutTx == 0 ? txId : pendingOutTx);
            } else if (prop == PtpPropCode.nikonLiveViewImageSize) {
              currentLiveViewSize = dr.readUint8();
              _sendResponse(socket, PtpResponseCode.ok, pendingOutTx == 0 ? txId : pendingOutTx);
            } else if (prop == PtpPropCode.nikonLiveViewImageCompression) {
              currentLiveViewCompression = dr.readUint8();
              _sendResponse(socket, PtpResponseCode.ok, pendingOutTx == 0 ? txId : pendingOutTx);
            }
          }
          pendingOutOp = null;
        } else if (type == PtpipPacketType.cmdRequest) {
          final r = PtpReader(payload);
          final phase = r.readUint32();
          final opCode = r.readUint16();
          final txId = r.readUint32();
          final params = <int>[];
          while (r.remaining >= 4) {
            params.add(r.readUint32());
          }
          if (phase == PtpipDataPhase.out) {
            pendingOutOp = opCode;
            pendingOutParams = params;
            pendingOutTx = txId;
          } else {
            _handleCommand(socket, opCode, txId, params);
          }
        }
      }
    });
  }

  void _sendDataAndOk(Socket socket, int txId, Uint8List data) {
    socket.add(PtpipCodec.buildStartDataPacket(transactionId: txId, totalDataLength: data.length));
    // Split intentionally into 2 TCP packets to exercise fragmentation parser
    final mid = data.length ~/ 2;
    if (mid > 0) {
      final first = PtpWriter()
        ..writeUint32(txId)
        ..writeBytes(Uint8List.sublistView(data, 0, mid));
      socket.add(PtpipCodec.wrapPacket(PtpipPacketType.data, first.toBytes()));
    }
    socket.add(
      PtpipCodec.buildEndDataPacket(
        transactionId: txId,
        data: Uint8List.sublistView(data, mid),
      ),
    );
    _sendResponse(socket, PtpResponseCode.ok, txId);
  }

  void _sendResponse(Socket socket, int code, int txId, [List<int> params = const []]) {
    final w = PtpWriter()
      ..writeUint16(code)
      ..writeUint32(txId);
    for (final p in params) {
      w.writeUint32(p);
    }
    socket.add(PtpipCodec.wrapPacket(PtpipPacketType.cmdResponse, w.toBytes()));
  }

  void _handleCommand(Socket socket, int opCode, int txId, List<int> params) {
    switch (opCode) {
      case PtpOpCode.openSession:
      case PtpOpCode.closeSession:
      case PtpOpCode.nikonDeviceReady:
      case PtpOpCode.nikonAfDrive:
      case PtpOpCode.nikonEndLiveView:
        _sendResponse(socket, PtpResponseCode.ok, txId);
        return;

      case PtpOpCode.nikonStartLiveView:
        liveViewStarted = true;
        _sendResponse(socket, PtpResponseCode.ok, txId);
        return;

      case PtpOpCode.nikonGetLiveViewImage:
        // Simulate Nikon Z30 1024-byte header followed by JPEG
        final frame = BytesBuilder()
          ..add(List<int>.filled(1024, 0x00))
          ..add(fakeJpeg);
        _sendDataAndOk(socket, txId, frame.toBytes());
        return;

      case PtpOpCode.nikonChangeAfArea:
        if (params.length >= 2) {
          lastAfX = params[0];
          lastAfY = params[1];
        }
        _sendResponse(socket, PtpResponseCode.ok, txId);
        return;

      case PtpOpCode.nikonInitiateCaptureRecInMedia:
        photoCaptured = true;
        _sendResponse(socket, PtpResponseCode.ok, txId);
        return;

      case PtpOpCode.nikonStartMovieRecInCard:
        movieStarted = true;
        _sendResponse(socket, PtpResponseCode.ok, txId);
        return;

      case PtpOpCode.nikonStopMovieRecInCard:
        movieStopped = true;
        _sendResponse(socket, PtpResponseCode.ok, txId);
        return;

      case PtpOpCode.getDeviceInfo:
        final w = PtpWriter()
          ..writeUint16(100)
          ..writeUint32(0x0000000A)
          ..writeUint16(100)
          ..writePtpString('Nikon')
          ..writeUint16(0)
          ..writeUint32(2)
          ..writeUint16(PtpOpCode.nikonStartLiveView)
          ..writeUint16(PtpOpCode.nikonGetLiveViewImage)
          ..writeUint32(0) // events
          ..writeUint32(0) // props
          ..writeUint32(0) // capture formats
          ..writeUint32(0) // image formats
          ..writePtpString('Nikon Corporation')
          ..writePtpString('Z 30')
          ..writePtpString('1.10')
          ..writePtpString('1234567');
        _sendDataAndOk(socket, txId, w.toBytes());
        return;

      case PtpOpCode.getDevicePropValue:
        if (params.firstOrNull == PtpPropCode.batteryLevel) {
          _sendDataAndOk(socket, txId, Uint8List.fromList([88]));
          return;
        }
        _sendResponse(socket, PtpResponseCode.devicePropNotSupported, txId);
        return;

      case PtpOpCode.getDevicePropDesc:
        final prop = params.firstOrNull;
        if (prop == PtpPropCode.exposureIndex) {
          final w = PtpWriter()
            ..writeUint16(PtpPropCode.exposureIndex)
            ..writeUint16(PtpDataType.uint16)
            ..writeUint8(1)
            ..writeUint16(100)
            ..writeUint16(currentIso)
            ..writeUint8(2) // enum
            ..writeUint16(3)
            ..writeUint16(100)
            ..writeUint16(400)
            ..writeUint16(1600);
          _sendDataAndOk(socket, txId, w.toBytes());
          return;
        }
        if (prop == PtpPropCode.fNumber) {
          final w = PtpWriter()
            ..writeUint16(PtpPropCode.fNumber)
            ..writeUint16(PtpDataType.uint16)
            ..writeUint8(1)
            ..writeUint16(350)
            ..writeUint16(450)
            ..writeUint8(2)
            ..writeUint16(2)
            ..writeUint16(350)
            ..writeUint16(450);
          _sendDataAndOk(socket, txId, w.toBytes());
          return;
        }
        if (prop == PtpPropCode.nikonExposureTime) {
          final w = PtpWriter()
            ..writeUint16(PtpPropCode.nikonExposureTime)
            ..writeUint16(PtpDataType.uint32)
            ..writeUint8(1)
            ..writeUint32(0x0001007D)
            ..writeUint32(0x000100FA)
            ..writeUint8(2)
            ..writeUint16(2)
            ..writeUint32(0x0001007D)
            ..writeUint32(0x000100FA);
          _sendDataAndOk(socket, txId, w.toBytes());
          return;
        }
        if (prop == PtpPropCode.nikonLiveViewImageSize) {
          final w = PtpWriter()
            ..writeUint16(PtpPropCode.nikonLiveViewImageSize)
            ..writeUint16(PtpDataType.uint8)
            ..writeUint8(1)
            ..writeUint8(2)
            ..writeUint8(currentLiveViewSize)
            ..writeUint8(2) // enum
            ..writeUint16(3)
            ..writeUint8(1)
            ..writeUint8(2)
            ..writeUint8(3);
          _sendDataAndOk(socket, txId, w.toBytes());
          return;
        }
        if (prop == PtpPropCode.nikonLiveViewImageCompression) {
          final w = PtpWriter()
            ..writeUint16(PtpPropCode.nikonLiveViewImageCompression)
            ..writeUint16(PtpDataType.uint8)
            ..writeUint8(1)
            ..writeUint8(0)
            ..writeUint8(currentLiveViewCompression)
            ..writeUint8(2) // enum
            ..writeUint16(6)
            ..writeUint8(0)
            ..writeUint8(1)
            ..writeUint8(2)
            ..writeUint8(3)
            ..writeUint8(4)
            ..writeUint8(5);
          _sendDataAndOk(socket, txId, w.toBytes());
          return;
        }
        _sendResponse(socket, PtpResponseCode.devicePropNotSupported, txId);
        return;

      case PtpOpCode.getStorageIDs:
        final w = PtpWriter()
          ..writeUint32(1)
          ..writeUint32(0x00010001);
        _sendDataAndOk(socket, txId, w.toBytes());
        return;

      case PtpOpCode.getObjectHandles:
        final w = PtpWriter()
          ..writeUint32(1)
          ..writeUint32(0x00000101);
        _sendDataAndOk(socket, txId, w.toBytes());
        return;

      case PtpOpCode.getObjectInfo:
        final w = PtpWriter()
          ..writeUint32(0x00010001) // storageID
          ..writeUint16(PtpObjectFormat.exifJpeg)
          ..writeUint16(0) // protection
          ..writeUint32(fakePhotoData.length)
          ..writeUint16(PtpObjectFormat.exifJpeg)
          ..writeUint32(fakeJpeg.length) // thumb size
          ..writeUint32(160)
          ..writeUint32(106)
          ..writeUint32(5568)
          ..writeUint32(3712)
          ..writeUint32(24)
          ..writeUint32(0)
          ..writeUint16(0)
          ..writeUint32(0)
          ..writeUint32(0)
          ..writePtpString('DSC_0001.JPG')
          ..writePtpString('20261228T213000');
        _sendDataAndOk(socket, txId, w.toBytes());
        return;

      case PtpOpCode.getThumb:
        _sendDataAndOk(socket, txId, fakeJpeg);
        return;

      case PtpOpCode.nikonGetLargeThumb:
        _sendDataAndOk(socket, txId, fakeLargeThumb);
        return;

      case PtpOpCode.getObject:
        _sendDataAndOk(socket, txId, fakePhotoData);
        return;

      case PtpOpCode.getPartialObject:
        final offset = params[1];
        final maxLen = params[2];
        final end = (offset + maxLen).clamp(0, fakePhotoData.length);
        final slice = Uint8List.sublistView(fakePhotoData, offset, end);
        _sendDataAndOk(socket, txId, slice);
        return;

      default:
        _sendResponse(socket, PtpResponseCode.operationNotSupported, txId);
    }
  }

  Future<void> stop() async {
    for (final s in _sockets) {
      s.destroy();
    }
    await _server.close();
  }
}

void main() {
  group('PtpipCodec formatting & parsing', () {
    test('formats Nikon aperture, shutter, exposure bias, and WB', () {
      expect(PtpipCodec.formatFNumber(350), 'F3.5');
      expect(PtpipCodec.formatFNumber(400), 'F4');
      expect(PtpipCodec.formatNikonShutter(0x000100FA), '1/250');
      expect(PtpipCodec.formatNikonShutter(0x001E000A), '3"');
      expect(PtpipCodec.formatNikonShutter(0xFFFFFFFF), 'Bulb');
      expect(PtpipCodec.formatNikonShutter(0xFFFFFFFD), 'Time');
      expect(PtpipCodec.formatExposureBias(-333), '-0.3 EV');
      expect(PtpipCodec.formatExposureBias(1000), '+1.0 EV');
      expect(PtpipCodec.formatExposureBias(0), '0.0 EV');
      expect(PtpipCodec.formatWhiteBalance(0x0002), '自动');
    });

    test('extracts JPEG from Z30 1024-byte LiveView header and supports hintOffset fast path', () {
      final jpeg = _makeFakeJpeg(32);
      final packet = BytesBuilder()
        ..add(List<int>.filled(1024, 0x11))
        ..add(jpeg);
      final frame = PtpipCodec.extractLiveViewJpeg(packet.toBytes());
      expect(frame, isNotNull);
      expect(frame!.headerLength, 1024);
      expect(frame.jpegBytes, equals(jpeg));

      final fast = PtpipCodec.extractLiveViewJpeg(packet.toBytes(), hintOffset: 1024);
      expect(fast, isNotNull);
      expect(fast!.headerLength, 1024);
      expect(fast.jpegBytes, equals(jpeg));
    });

    test('round-trips DevicePropDesc with enum values', () {
      final w = PtpWriter()
        ..writeUint16(PtpPropCode.exposureIndex)
        ..writeUint16(PtpDataType.uint16)
        ..writeUint8(1)
        ..writeUint16(100)
        ..writeUint16(800)
        ..writeUint8(2)
        ..writeUint16(2)
        ..writeUint16(100)
        ..writeUint16(800);
      final parsed = PtpipCodec.parseDevicePropDesc(w.toBytes());
      expect(parsed.propCode, PtpPropCode.exposureIndex);
      expect(parsed.writable, isTrue);
      expect(parsed.currentValue, 800);
      expect(parsed.enumValues, [100, 800]);
    });

    test('computes histogram accurately for pure white and pure red pixels', () {
      // 4x4 pure white RGBA image
      final white = Uint8List.fromList(List<int>.filled(4 * 4 * 4, 255));
      final wHist = computeHistogramFromRgba(white, 4, 4, stride: 1);
      expect(wHist.luma.last, closeTo(1.0, 0.001));
      expect(wHist.r.last, closeTo(1.0, 0.001));
      expect(wHist.luma.first, 0.0);

      // 4x4 pure red RGBA image (255, 0, 0, 255)
      final red = Uint8List(4 * 4 * 4);
      for (var i = 0; i < red.length; i += 4) {
        red[i] = 255;
        red[i + 3] = 255;
      }
      final rHist = computeHistogramFromRgba(red, 4, 4, stride: 1);
      expect(rHist.r.last, closeTo(1.0, 0.001));
      expect(rHist.g.first, closeTo(1.0, 0.001));
      expect(rHist.b.first, closeTo(1.0, 0.001));
    });
  });

  group('Mock Nikon Z30 end-to-end integration', () {
    late MockNikonZ30Server server;
    late Directory tempDir;
    late NikonZ30Controller controller;

    setUp(() async {
      server = MockNikonZ30Server();
      await server.start();
      tempDir = await Directory.systemTemp.createTemp('z30_test_');
      controller = NikonZ30Controller(
        tempDirProvider: () async => tempDir,
      );
    });

    tearDown(() async {
      controller.dispose();
      await server.stop();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('connects, handles Probe, reads/sets ISO, streams LiveView, downloads chunked photo', () async {
      await controller.connect(host: '127.0.0.1', port: server.port);

      expect(controller.isConnected, isTrue);
      expect(controller.cameraName, 'Z 30');
      expect(controller.batteryLevel, 88);
      expect(server.receivedProbeResponse, isTrue);
      expect(server.liveViewStarted, isTrue);

      // Wait briefly for first LiveView frame
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(controller.currentFrame, isNotNull);
      expect(controller.liveViewHeaderLen, 1024);
      expect(controller.currentFrame, equals(server.fakeJpeg));

      // Change ISO via controller
      final isoParam = controller.paramByCode(PtpPropCode.exposureIndex);
      expect(isoParam, isNotNull);
      expect(isoParam!.displayValue, 'ISO 400');
      final ok = await controller.setParameter(isoParam, 1600);
      expect(ok, isTrue);
      expect(server.currentIso, 1600);

      // Touch AF, Capture, Movie Rec
      await controller.focusAtNormalized(0.5, 0.5);
      expect(server.lastAfX, 320);
      expect(server.lastAfY, 212);

      await controller.capturePhoto();
      expect(server.photoCaptured, isTrue);

      await controller.toggleMovieRecording();
      expect(controller.isRecording, isTrue);
      expect(server.movieStarted, isTrue);
      await controller.toggleMovieRecording();
      expect(controller.isRecording, isFalse);
      expect(server.movieStopped, isTrue);

      // Verify LiveView size (0xD1AC) is maxed at 3 and compression (0xD1BC) uses sweet spot 2
      expect(controller.supportedLiveViewSizes, [1, 2, 3]);
      expect(server.currentLiveViewSize, 3);
      expect(controller.supportedLiveViewCompressions, [0, 1, 2, 3, 4, 5]);
      expect(server.currentLiveViewCompression, 2);

      // Pause LiveView for gallery, load gallery, test 2MP fast preview & full download
      await controller.setLiveViewPausedForGallery(true);
      await controller.loadGallery();
      expect(controller.photos.length, 1);
      final photo = controller.photos.first;
      expect(photo.filename, 'DSC_0001.JPG');

      // Wait for thumbnail
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(controller.photos.first.thumbnail, equals(server.fakeJpeg));

      // Fast 2MP preview via Nikon GetLargeThumb (0x90C4)
      final fastFile = await controller.downloadFastPreviewToFile(photo);
      expect(fastFile, isNotNull);
      expect(fastFile!.path.endsWith('_2MP.jpg'), isTrue);
      expect(await fastFile.readAsBytes(), equals(server.fakeLargeThumb));

      final file = await controller.downloadMediaToFile(photo);
      expect(file, isNotNull);
      expect(file!.existsSync(), isTrue);
      final bytes = await file.readAsBytes();
      expect(bytes.length, server.fakePhotoData.length);
      expect(bytes, equals(server.fakePhotoData));

      await controller.disconnect();
      expect(controller.isConnected, isFalse);
    });
  });
}
