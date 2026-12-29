/// PTP/IP packet types, standard PTP codes, and Nikon vendor extension codes.
library;

class PtpipPacketType {
  PtpipPacketType._();

  static const int initCommandRequest = 1;
  static const int initCommandAck = 2;
  static const int initEventRequest = 3;
  static const int initEventAck = 4;
  static const int initFail = 5;
  static const int cmdRequest = 6;
  static const int cmdResponse = 7;
  static const int event = 8;
  static const int startData = 9;
  static const int data = 10;
  static const int cancel = 11;
  static const int endData = 12;
  static const int probeRequest = 13;
  static const int probeResponse = 14;
}

class PtpipDataPhase {
  PtpipDataPhase._();

  /// No data phase or data flows from camera to host (Data-In).
  static const int noDataOrIn = 1;

  /// Data flows from host to camera (Data-Out).
  static const int out = 2;
}

class PtpOpCode {
  PtpOpCode._();

  // Standard PTP 1.0/1.1
  static const int getDeviceInfo = 0x1001;
  static const int openSession = 0x1002;
  static const int closeSession = 0x1003;
  static const int getStorageIDs = 0x1004;
  static const int getStorageInfo = 0x1005;
  static const int getNumObjects = 0x1006;
  static const int getObjectHandles = 0x1007;
  static const int getObjectInfo = 0x1008;
  static const int getObject = 0x1009;
  static const int getThumb = 0x100A;
  static const int initiateCapture = 0x100E;
  static const int getDevicePropDesc = 0x1014;
  static const int getDevicePropValue = 0x1015;
  static const int setDevicePropValue = 0x1016;
  static const int getPartialObject = 0x101B;

  // Nikon vendor extensions
  static const int nikonAfDrive = 0x90C1;
  static const int nikonGetLargeThumb = 0x90C4;
  static const int nikonDeviceReady = 0x90C8;
  static const int nikonStartLiveView = 0x9201;
  static const int nikonEndLiveView = 0x9202;
  static const int nikonGetLiveViewImage = 0x9203;
  static const int nikonChangeAfArea = 0x9205;
  static const int nikonInitiateCaptureRecInMedia = 0x9207;
  static const int nikonStartMovieRecInCard = 0x920A;
  static const int nikonStopMovieRecInCard = 0x920B;
}

class PtpPropCode {
  PtpPropCode._();

  static const int batteryLevel = 0x5001;
  static const int whiteBalance = 0x5005;
  static const int fNumber = 0x5007;
  static const int focalLength = 0x5008;
  static const int exposureTime = 0x500D;
  static const int exposureProgramMode = 0x500E;
  static const int exposureIndex = 0x500F; // ISO
  static const int exposureBiasCompensation = 0x5010;

  // Nikon extensions
  static const int nikonExposureTime = 0xD100;
  static const int nikonLiveViewStatus = 0xD1A2;
  static const int nikonLiveViewProhibition = 0xD1A4;
  static const int nikonLiveViewImageSize = 0xD1AC;
  static const int nikonLiveViewImageCompression = 0xD1BC;
  static const int nikonMovieRecStatus = 0xD1B8;
}

class PtpResponseCode {
  PtpResponseCode._();

  static const int ok = 0x2001;
  static const int generalError = 0x2002;
  static const int sessionNotOpen = 0x2003;
  static const int invalidTransactionId = 0x2004;
  static const int operationNotSupported = 0x2005;
  static const int parameterNotSupported = 0x2006;
  static const int incompleteTransfer = 0x2007;
  static const int invalidStorageId = 0x2008;
  static const int invalidObjectHandle = 0x2009;
  static const int devicePropNotSupported = 0x200A;
  static const int noThumbnailPresent = 0x2010;
  static const int deviceBusy = 0x2019;
  static const int invalidDevicePropValue = 0x201C;
  static const int invalidParameter = 0x201D;
  static const int sessionAlreadyOpen = 0x201E;
  static const int accessDenied = 0x200F;

  // Nikon vendor response codes
  static const int nikonOutOfFocus = 0xA002;
  static const int nikonShutterSpeedBulb = 0xA003;
  static const int nikonNotLiveView = 0xA00B;
  static const int nikonCaptureAlreadyTerminated = 0xA004;

  static String describe(int code) {
    switch (code) {
      case ok:
        return 'OK';
      case generalError:
        return 'GeneralError (0x2002)';
      case sessionNotOpen:
        return 'SessionNotOpen (0x2003)';
      case operationNotSupported:
        return 'OperationNotSupported (0x2005)';
      case parameterNotSupported:
        return 'ParameterNotSupported (0x2006)';
      case invalidObjectHandle:
        return 'InvalidObjectHandle (0x2009)';
      case devicePropNotSupported:
        return 'DevicePropNotSupported (0x200A)';
      case noThumbnailPresent:
        return 'NoThumbnailPresent (0x2010)';
      case deviceBusy:
        return 'DeviceBusy (0x2019)';
      case invalidDevicePropValue:
        return 'InvalidDevicePropValue (0x201C)';
      case invalidParameter:
        return 'InvalidParameter (0x201D)';
      case sessionAlreadyOpen:
        return 'SessionAlreadyOpen (0x201E)';
      case accessDenied:
        return 'AccessDenied (0x200F)';
      case nikonOutOfFocus:
        return 'NikonOutOfFocus (0xA002)';
      case nikonNotLiveView:
        return 'NikonNotLiveView (0xA00B)';
      default:
        return '0x${code.toRadixString(16).toUpperCase().padLeft(4, '0')}';
    }
  }
}

class PtpEventCode {
  PtpEventCode._();

  static const int cancelTransaction = 0x4001;
  static const int objectAdded = 0x4002;
  static const int objectRemoved = 0x4003;
  static const int storeAdded = 0x4004;
  static const int storeRemoved = 0x4005;
  static const int devicePropChanged = 0x4006;
  static const int objectInfoChanged = 0x4007;
  static const int captureComplete = 0x400D;
  static const int nikonObjectAddedInSdram = 0xC101;
  static const int nikonRecordingInterrupted = 0xC105;

  static String describe(int code) {
    switch (code) {
      case objectAdded:
        return 'ObjectAdded';
      case objectRemoved:
        return 'ObjectRemoved';
      case devicePropChanged:
        return 'DevicePropChanged';
      case objectInfoChanged:
        return 'ObjectInfoChanged';
      case captureComplete:
        return 'CaptureComplete';
      case nikonObjectAddedInSdram:
        return 'NikonObjectAddedInSdram';
      case nikonRecordingInterrupted:
        return 'NikonRecordingInterrupted';
      default:
        return '0x${code.toRadixString(16).toUpperCase().padLeft(4, '0')}';
    }
  }
}

class PtpDataType {
  PtpDataType._();

  static const int int8 = 0x0001;
  static const int uint8 = 0x0002;
  static const int int16 = 0x0003;
  static const int uint16 = 0x0004;
  static const int int32 = 0x0005;
  static const int uint32 = 0x0006;
  static const int int64 = 0x0007;
  static const int uint64 = 0x0008;
  static const int string = 0xFFFF;
}

class PtpObjectFormat {
  PtpObjectFormat._();

  static const int association = 0x3001; // Directory / folder
  static const int exifJpeg = 0x3801;
  static const int jfif = 0x3808;
  static const int undefined = 0x3000; // Nikon NEF RAW often uses 0x3000
  static const int mov = 0x300D;
  static const int mp4 = 0xB982;
}
