import 'dart:typed_data';

import '../models/camera_models.dart';
import 'ptpip_constants.dart';

/// Little-endian binary writer for PTP/IP packets and property payloads.
class PtpWriter {
  final BytesBuilder _builder = BytesBuilder(copy: false);

  int get length => _builder.length;

  void writeUint8(int value) {
    _builder.addByte(value & 0xFF);
  }

  void writeInt8(int value) {
    final bd = ByteData(1)..setInt8(0, value);
    _builder.add(bd.buffer.asUint8List());
  }

  void writeUint16(int value) {
    final bd = ByteData(2)..setUint16(0, value, Endian.little);
    _builder.add(bd.buffer.asUint8List());
  }

  void writeInt16(int value) {
    final bd = ByteData(2)..setInt16(0, value, Endian.little);
    _builder.add(bd.buffer.asUint8List());
  }

  void writeUint32(int value) {
    final bd = ByteData(4)..setUint32(0, value, Endian.little);
    _builder.add(bd.buffer.asUint8List());
  }

  void writeInt32(int value) {
    final bd = ByteData(4)..setInt32(0, value, Endian.little);
    _builder.add(bd.buffer.asUint8List());
  }

  void writeUint64(int value) {
    final bd = ByteData(8)..setUint64(0, value, Endian.little);
    _builder.add(bd.buffer.asUint8List());
  }

  void writeBytes(List<int> bytes) {
    _builder.add(bytes);
  }

  /// Null-terminated UTF-16LE string (used in PTPIP InitCommandRequest).
  void writeNullTerminatedUtf16Le(String text) {
    for (final unit in text.codeUnits) {
      writeUint16(unit);
    }
    writeUint16(0);
  }

  /// Standard PTP String: 1-byte char count (including null terminator) + UTF-16LE.
  void writePtpString(String text) {
    if (text.isEmpty) {
      writeUint8(0);
      return;
    }
    final units = text.codeUnits;
    writeUint8(units.length + 1);
    for (final unit in units) {
      writeUint16(unit);
    }
    writeUint16(0);
  }

  void writeTypedValue(int dataType, Object value) {
    switch (dataType) {
      case PtpDataType.int8:
        writeInt8(value as int);
        return;
      case PtpDataType.uint8:
        writeUint8(value as int);
        return;
      case PtpDataType.int16:
        writeInt16(value as int);
        return;
      case PtpDataType.uint16:
        writeUint16(value as int);
        return;
      case PtpDataType.int32:
        writeInt32(value as int);
        return;
      case PtpDataType.uint32:
        writeUint32(value as int);
        return;
      case PtpDataType.uint64:
        writeUint64(value as int);
        return;
      case PtpDataType.string:
        writePtpString(value as String);
        return;
      default:
        throw UnsupportedError('Unsupported PTP data type: 0x${dataType.toRadixString(16)}');
    }
  }

  Uint8List toBytes() => _builder.toBytes();
}

/// Little-endian binary reader for PTP/IP packets and datasets.
class PtpReader {
  final Uint8List bytes;
  final ByteData _bd;
  int offset = 0;

  PtpReader(this.bytes)
      : _bd = ByteData.sublistView(bytes);

  int get remaining => bytes.length - offset;

  void _ensure(int count) {
    if (offset + count > bytes.length) {
      throw RangeError(
        'PtpReader underflow: need $count bytes at offset $offset, total ${bytes.length}',
      );
    }
  }

  int readUint8() {
    _ensure(1);
    return _bd.getUint8(offset++);
  }

  int readInt8() {
    _ensure(1);
    return _bd.getInt8(offset++);
  }

  int readUint16() {
    _ensure(2);
    final v = _bd.getUint16(offset, Endian.little);
    offset += 2;
    return v;
  }

  int readInt16() {
    _ensure(2);
    final v = _bd.getInt16(offset, Endian.little);
    offset += 2;
    return v;
  }

  int readUint32() {
    _ensure(4);
    final v = _bd.getUint32(offset, Endian.little);
    offset += 4;
    return v;
  }

  int readInt32() {
    _ensure(4);
    final v = _bd.getInt32(offset, Endian.little);
    offset += 4;
    return v;
  }

  int readUint64() {
    _ensure(8);
    final v = _bd.getUint64(offset, Endian.little);
    offset += 8;
    return v;
  }

  Uint8List readBytes(int count) {
    _ensure(count);
    final slice = Uint8List.sublistView(bytes, offset, offset + count);
    offset += count;
    return Uint8List.fromList(slice);
  }

  void skip(int count) {
    _ensure(count);
    offset += count;
  }

  String readPtpString() {
    if (remaining < 1) return '';
    final charCount = readUint8();
    if (charCount == 0) return '';
    final units = <int>[];
    for (var i = 0; i < charCount; i++) {
      if (remaining < 2) break;
      final unit = readUint16();
      if (unit != 0) {
        units.add(unit);
      }
    }
    return String.fromCharCodes(units);
  }

  String readNullTerminatedUtf16Le() {
    final units = <int>[];
    while (remaining >= 2) {
      final unit = readUint16();
      if (unit == 0) break;
      units.add(unit);
    }
    return String.fromCharCodes(units);
  }

  List<int> readUint16Array() {
    final count = readUint32();
    final out = <int>[];
    for (var i = 0; i < count; i++) {
      out.add(readUint16());
    }
    return out;
  }

  List<int> readUint32Array() {
    final count = readUint32();
    final out = <int>[];
    for (var i = 0; i < count; i++) {
      out.add(readUint32());
    }
    return out;
  }

  Object readTypedValue(int dataType) {
    switch (dataType) {
      case PtpDataType.int8:
        return readInt8();
      case PtpDataType.uint8:
        return readUint8();
      case PtpDataType.int16:
        return readInt16();
      case PtpDataType.uint16:
        return readUint16();
      case PtpDataType.int32:
        return readInt32();
      case PtpDataType.uint32:
        return readUint32();
      case PtpDataType.uint64:
        return readUint64();
      case PtpDataType.string:
        return readPtpString();
      default:
        throw UnsupportedError('Unsupported PTP data type: 0x${dataType.toRadixString(16)}');
    }
  }
}

class ParsedDevicePropDesc {
  final int propCode;
  final int dataType;
  final bool writable;
  final Object factoryDefault;
  final Object currentValue;
  final List<Object> enumValues;

  const ParsedDevicePropDesc({
    required this.propCode,
    required this.dataType,
    required this.writable,
    required this.factoryDefault,
    required this.currentValue,
    required this.enumValues,
  });
}

class LiveViewFrame {
  final int headerLength;
  final Uint8List jpegBytes;

  const LiveViewFrame({
    required this.headerLength,
    required this.jpegBytes,
  });
}

/// Binary packet builders and parsers for PTP/IP.
class PtpipCodec {
  PtpipCodec._();

  static const int protocolVersion = 0x00010000;

  static Uint8List wrapPacket(int packetType, Uint8List payload) {
    final totalLength = 8 + payload.length;
    final writer = PtpWriter()
      ..writeUint32(totalLength)
      ..writeUint32(packetType)
      ..writeBytes(payload);
    return writer.toBytes();
  }

  static Uint8List buildInitCommandRequest({
    required List<int> guid,
    required String friendlyName,
  }) {
    if (guid.length != 16) {
      throw ArgumentError('GUID must be 16 bytes, got ${guid.length}');
    }
    final payload = PtpWriter()
      ..writeBytes(guid)
      ..writeNullTerminatedUtf16Le(friendlyName)
      ..writeUint32(protocolVersion);
    return wrapPacket(PtpipPacketType.initCommandRequest, payload.toBytes());
  }

  static Uint8List buildInitEventRequest(int connectionNumber) {
    final payload = PtpWriter()..writeUint32(connectionNumber);
    return wrapPacket(PtpipPacketType.initEventRequest, payload.toBytes());
  }

  static Uint8List buildProbeResponse() {
    return wrapPacket(PtpipPacketType.probeResponse, Uint8List(0));
  }

  static Uint8List buildCmdRequest({
    required int dataPhaseInfo,
    required int opCode,
    required int transactionId,
    List<int> params = const [],
  }) {
    final payload = PtpWriter()
      ..writeUint32(dataPhaseInfo)
      ..writeUint16(opCode)
      ..writeUint32(transactionId);
    for (final p in params) {
      payload.writeUint32(p);
    }
    return wrapPacket(PtpipPacketType.cmdRequest, payload.toBytes());
  }

  static Uint8List buildStartDataPacket({
    required int transactionId,
    required int totalDataLength,
  }) {
    final payload = PtpWriter()
      ..writeUint32(transactionId)
      ..writeUint64(totalDataLength);
    return wrapPacket(PtpipPacketType.startData, payload.toBytes());
  }

  static Uint8List buildEndDataPacket({
    required int transactionId,
    required Uint8List data,
  }) {
    final payload = PtpWriter()
      ..writeUint32(transactionId)
      ..writeBytes(data);
    return wrapPacket(PtpipPacketType.endData, payload.toBytes());
  }

  static CameraDeviceSummary parseDeviceInfo(Uint8List data) {
    final r = PtpReader(data);
    r.readUint16(); // standardVersion
    r.readUint32(); // vendorExtensionID
    r.readUint16(); // vendorExtensionVersion
    r.readPtpString(); // vendorExtensionDesc
    r.readUint16(); // functionalMode
    final ops = r.readUint16Array().toSet();
    r.readUint16Array(); // eventsSupported
    final props = r.readUint16Array().toSet();
    r.readUint16Array(); // captureFormats
    r.readUint16Array(); // imageFormats
    final manufacturer = r.readPtpString();
    final model = r.readPtpString();
    final deviceVersion = r.readPtpString();
    final serialNumber = r.readPtpString();
    return CameraDeviceSummary(
      manufacturer: manufacturer,
      model: model,
      deviceVersion: deviceVersion,
      serialNumber: serialNumber,
      operationsSupported: ops,
      devicePropsSupported: props,
    );
  }

  static List<int> parseUint32ArrayDataset(Uint8List data) {
    if (data.length < 4) return const [];
    return PtpReader(data).readUint32Array();
  }

  static ParsedDevicePropDesc parseDevicePropDesc(Uint8List data) {
    final r = PtpReader(data);
    final propCode = r.readUint16();
    final dataType = r.readUint16();
    final getSet = r.readUint8();
    final factoryDefault = r.readTypedValue(dataType);
    final currentValue = r.readTypedValue(dataType);
    final enumValues = <Object>[];

    if (r.remaining >= 1) {
      final formFlag = r.readUint8();
      if (formFlag == 1 && r.remaining > 0) {
        // Range form: min, max, step
        final minVal = r.readTypedValue(dataType);
        final maxVal = r.readTypedValue(dataType);
        final stepVal = r.readTypedValue(dataType);
        if (minVal is int && maxVal is int && stepVal is int && stepVal > 0) {
          var count = 0;
          for (var v = minVal; v <= maxVal && count < 80; v += stepVal) {
            enumValues.add(v);
            count++;
          }
        }
      } else if (formFlag == 2 && r.remaining >= 2) {
        // Enumeration form: uint16 count + values
        final count = r.readUint16();
        for (var i = 0; i < count && r.remaining > 0; i++) {
          enumValues.add(r.readTypedValue(dataType));
        }
      }
    }

    return ParsedDevicePropDesc(
      propCode: propCode,
      dataType: dataType,
      writable: getSet == 0x01,
      factoryDefault: factoryDefault,
      currentValue: currentValue,
      enumValues: enumValues,
    );
  }

  static PhotoItem parseObjectInfo(int handle, Uint8List data) {
    final r = PtpReader(data);
    r.readUint32(); // storageID
    final objectFormat = r.readUint16();
    r.readUint16(); // protectionStatus
    final compressedSize = r.readUint32();
    r.readUint16(); // thumbFormat
    final thumbSize = r.readUint32();
    r.readUint32(); // thumbPixWidth
    r.readUint32(); // thumbPixHeight
    final imagePixWidth = r.readUint32();
    final imagePixHeight = r.readUint32();
    r.readUint32(); // imageBitDepth
    r.readUint32(); // parentObject
    r.readUint16(); // associationType
    r.readUint32(); // associationDesc
    r.readUint32(); // sequenceNumber
    final filename = r.readPtpString();
    final captureDate = r.readPtpString();

    return PhotoItem(
      handle: handle,
      filename: filename.isEmpty ? 'IMG_${handle.toRadixString(16)}.JPG' : filename,
      objectFormat: objectFormat,
      compressedSize: compressedSize,
      thumbSize: thumbSize,
      width: imagePixWidth,
      height: imagePixHeight,
      captureDate: captureDate,
    );
  }

  /// Extracts the embedded JPEG from Nikon LiveView payload by checking
  /// [hintOffset] in O(1) first, then falling back to scanning for `FF D8 FF`.
  static LiveViewFrame? extractLiveViewJpeg(
    Uint8List payload, {
    int hintOffset = 0,
  }) {
    if (payload.length < 4) return null;
    if (hintOffset > 0 &&
        hintOffset <= payload.length - 3 &&
        payload[hintOffset] == 0xFF &&
        payload[hintOffset + 1] == 0xD8 &&
        payload[hintOffset + 2] == 0xFF) {
      return LiveViewFrame(
        headerLength: hintOffset,
        jpegBytes: Uint8List.sublistView(payload, hintOffset),
      );
    }
    for (var i = 0; i <= payload.length - 3; i++) {
      if (payload[i] == 0xFF && payload[i + 1] == 0xD8 && payload[i + 2] == 0xFF) {
        return LiveViewFrame(
          headerLength: i,
          jpegBytes: Uint8List.sublistView(payload, i),
        );
      }
    }
    return null;
  }

  static String formatPropValue(int propCode, Object value) {
    if (value is! int) return value.toString();
    switch (propCode) {
      case PtpPropCode.fNumber:
        return formatFNumber(value);
      case PtpPropCode.nikonExposureTime:
        return formatNikonShutter(value);
      case PtpPropCode.exposureTime:
        return formatStandardShutter(value);
      case PtpPropCode.exposureIndex:
        return 'ISO $value';
      case PtpPropCode.exposureBiasCompensation:
        return formatExposureBias(value);
      case PtpPropCode.whiteBalance:
        return formatWhiteBalance(value);
      case PtpPropCode.batteryLevel:
        return '$value%';
      default:
        return value.toString();
    }
  }

  static String formatFNumber(int raw) {
    if (raw <= 0) return 'F--';
    final f = raw / 100.0;
    final str = f == f.roundToDouble() ? f.toStringAsFixed(0) : f.toStringAsFixed(1);
    return 'F$str';
  }

  /// Nikon 0xD100 shutter speed: upper 16 bits = numerator, lower 16 bits = denominator.
  static String formatNikonShutter(int raw) {
    final unsigned = raw & 0xFFFFFFFF;
    if (unsigned == 0xFFFFFFFF) return 'Bulb';
    if (unsigned == 0xFFFFFFFD) return 'Time';
    if (unsigned == 0xFFFFFFFE) return 'X-Sync';
    final num = (unsigned >> 16) & 0xFFFF;
    final den = unsigned & 0xFFFF;
    if (den == 0 || num == 0) return '--';
    if (num >= den) {
      final sec = num / den;
      final str = sec == sec.roundToDouble()
          ? sec.toStringAsFixed(0)
          : sec.toStringAsFixed(1);
      return '$str"';
    }
    // Simplify common 1/N fractions cleanly
    if (num == 1) {
      return '1/$den';
    }
    final approxDen = (den / num).round();
    if (approxDen >= 2) {
      return '1/$approxDen';
    }
    return '$num/$den';
  }

  /// Standard PTP 0x500D shutter speed in 1/10000s units.
  static String formatStandardShutter(int raw) {
    if (raw <= 0) return '--';
    if (raw >= 10000) {
      final sec = raw / 10000.0;
      return '${sec == sec.roundToDouble() ? sec.toStringAsFixed(0) : sec.toStringAsFixed(1)}"';
    }
    final den = (10000 / raw).round();
    return '1/$den';
  }

  static String formatExposureBias(int milliev) {
    if (milliev == 0) return '0.0 EV';
    final ev = milliev / 1000.0;
    final sign = ev > 0 ? '+' : '';
    return '$sign${ev.toStringAsFixed(1)} EV';
  }

  static String formatWhiteBalance(int code) {
    switch (code) {
      case 0x0002:
        return '自动';
      case 0x0004:
        return '晴天';
      case 0x0005:
        return '荧光灯';
      case 0x0006:
        return '白炽灯';
      case 0x0007:
        return '闪光灯';
      case 0x8010:
        return '阴天';
      case 0x8011:
        return '阴影';
      case 0x8012:
        return '色温';
      case 0x8013:
        return '手动预设';
      default:
        return '0x${code.toRadixString(16).toUpperCase()}';
    }
  }
}
