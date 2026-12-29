import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppThemeChoice { system, light, dark }

enum PeakingColorChoice { red, yellow, cyan, green }

/// Nikon `LiveViewImageSize (0xD1AC)` presets.
enum LiveViewQualityChoice { smooth, balanced, high }

extension LiveViewQualityChoiceX on LiveViewQualityChoice {
  String get label => switch (this) {
        LiveViewQualityChoice.smooth => '流畅',
        LiveViewQualityChoice.balanced => '均衡',
        LiveViewQualityChoice.high => '高清',
      };

  /// Nikon PTP `0xD1AC` value: 1=QVGA, 2=VGA, 3=XGA.
  int get ptpValue => switch (this) {
        LiveViewQualityChoice.smooth => 1,
        LiveViewQualityChoice.balanced => 2,
        LiveViewQualityChoice.high => 3,
      };

  LiveViewQualityChoice get next => switch (this) {
        LiveViewQualityChoice.smooth => LiveViewQualityChoice.balanced,
        LiveViewQualityChoice.balanced => LiveViewQualityChoice.high,
        LiveViewQualityChoice.high => LiveViewQualityChoice.smooth,
      };
}

extension PeakingColorChoiceX on PeakingColorChoice {
  String get label => switch (this) {
        PeakingColorChoice.red => '红',
        PeakingColorChoice.yellow => '黄',
        PeakingColorChoice.cyan => '青',
        PeakingColorChoice.green => '绿',
      };

  Color get color => switch (this) {
        PeakingColorChoice.red => const Color(0xFFFF3B30),
        PeakingColorChoice.yellow => const Color(0xFFFFD60A),
        PeakingColorChoice.cyan => const Color(0xFF32ADE6),
        PeakingColorChoice.green => const Color(0xFF30D158),
      };

  (double r, double g, double b) get rgb => switch (this) {
        PeakingColorChoice.red => (1.0, 0.23, 0.19),
        PeakingColorChoice.yellow => (1.0, 0.84, 0.04),
        PeakingColorChoice.cyan => (0.20, 0.68, 0.90),
        PeakingColorChoice.green => (0.19, 0.82, 0.35),
      };
}

/// Persistent user preferences for Z30 Link (theme, camera IP, monitor assists).
class AppSettings extends ChangeNotifier {
  static const String _kTheme = 'theme_choice';
  static const String _kHost = 'camera_host';
  static const String _kFillPortrait = 'fill_portrait';
  static const String _kFillLandscape = 'fill_landscape';
  static const String _kShowGrid = 'show_grid';
  static const String _kShowHistogram = 'show_histogram';
  static const String _kShowZebra = 'show_zebra';
  static const String _kZebraThreshold = 'zebra_threshold';
  static const String _kShowPeaking = 'show_peaking';
  static const String _kPeakingThreshold = 'peaking_threshold';
  static const String _kPeakingColor = 'peaking_color';
  static const String _kLiveViewQuality = 'live_view_quality';

  SharedPreferences? _prefs;

  AppThemeChoice _themeChoice = AppThemeChoice.system;
  String _cameraHost = '192.168.1.1';
  bool _fillPortrait = false;
  bool _fillLandscape = true;
  bool _showGrid = true;
  bool _showHistogram = false;
  bool _showZebra = false;
  double _zebraThreshold = 0.90;
  bool _showPeaking = false;
  double _peakingThreshold = 0.22;
  PeakingColorChoice _peakingColor = PeakingColorChoice.red;
  LiveViewQualityChoice _liveViewQuality = LiveViewQualityChoice.high;

  AppThemeChoice get themeChoice => _themeChoice;
  String get cameraHost => _cameraHost;
  bool get fillPortrait => _fillPortrait;
  bool get fillLandscape => _fillLandscape;
  bool get showGrid => _showGrid;
  bool get showHistogram => _showHistogram;
  bool get showZebra => _showZebra;
  double get zebraThreshold => _zebraThreshold;
  bool get showPeaking => _showPeaking;
  double get peakingThreshold => _peakingThreshold;
  PeakingColorChoice get peakingColor => _peakingColor;
  LiveViewQualityChoice get liveViewQuality => _liveViewQuality;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;
      final themeIdx = prefs.getInt(_kTheme);
      if (themeIdx != null && themeIdx >= 0 && themeIdx < AppThemeChoice.values.length) {
        _themeChoice = AppThemeChoice.values[themeIdx];
      }
      _cameraHost = prefs.getString(_kHost) ?? _cameraHost;
      _fillPortrait = prefs.getBool(_kFillPortrait) ?? _fillPortrait;
      _fillLandscape = prefs.getBool(_kFillLandscape) ?? _fillLandscape;
      _showGrid = prefs.getBool(_kShowGrid) ?? _showGrid;
      _showHistogram = prefs.getBool(_kShowHistogram) ?? _showHistogram;
      _showZebra = prefs.getBool(_kShowZebra) ?? _showZebra;
      _zebraThreshold = (prefs.getDouble(_kZebraThreshold) ?? _zebraThreshold).clamp(0.70, 0.98);
      _showPeaking = prefs.getBool(_kShowPeaking) ?? _showPeaking;
      _peakingThreshold = (prefs.getDouble(_kPeakingThreshold) ?? _peakingThreshold).clamp(0.08, 0.60);
      final peakColorIdx = prefs.getInt(_kPeakingColor);
      if (peakColorIdx != null &&
          peakColorIdx >= 0 &&
          peakColorIdx < PeakingColorChoice.values.length) {
        _peakingColor = PeakingColorChoice.values[peakColorIdx];
      }
      final lvQualityIdx = prefs.getInt(_kLiveViewQuality);
      if (lvQualityIdx != null &&
          lvQualityIdx >= 0 &&
          lvQualityIdx < LiveViewQualityChoice.values.length) {
        _liveViewQuality = LiveViewQualityChoice.values[lvQualityIdx];
      }
      notifyListeners();
    } catch (_) {
      // Fallback to in-memory defaults in headless tests
    }
  }

  void setThemeChoice(AppThemeChoice value) {
    if (_themeChoice == value) return;
    _themeChoice = value;
    _prefs?.setInt(_kTheme, value.index);
    notifyListeners();
  }

  void setCameraHost(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty || _cameraHost == trimmed) return;
    _cameraHost = trimmed;
    _prefs?.setString(_kHost, trimmed);
    notifyListeners();
  }

  void setFillPortrait(bool value) {
    if (_fillPortrait == value) return;
    _fillPortrait = value;
    _prefs?.setBool(_kFillPortrait, value);
    notifyListeners();
  }

  void setFillLandscape(bool value) {
    if (_fillLandscape == value) return;
    _fillLandscape = value;
    _prefs?.setBool(_kFillLandscape, value);
    notifyListeners();
  }

  void setShowGrid(bool value) {
    if (_showGrid == value) return;
    _showGrid = value;
    _prefs?.setBool(_kShowGrid, value);
    notifyListeners();
  }

  void setShowHistogram(bool value) {
    if (_showHistogram == value) return;
    _showHistogram = value;
    _prefs?.setBool(_kShowHistogram, value);
    notifyListeners();
  }

  void setShowZebra(bool value) {
    if (_showZebra == value) return;
    _showZebra = value;
    _prefs?.setBool(_kShowZebra, value);
    notifyListeners();
  }

  void setZebraThreshold(double value) {
    final clamped = value.clamp(0.70, 0.98);
    if ((_zebraThreshold - clamped).abs() < 0.001) return;
    _zebraThreshold = clamped;
    _prefs?.setDouble(_kZebraThreshold, clamped);
    notifyListeners();
  }

  void setShowPeaking(bool value) {
    if (_showPeaking == value) return;
    _showPeaking = value;
    _prefs?.setBool(_kShowPeaking, value);
    notifyListeners();
  }

  void setPeakingThreshold(double value) {
    final clamped = value.clamp(0.08, 0.60);
    if ((_peakingThreshold - clamped).abs() < 0.001) return;
    _peakingThreshold = clamped;
    _prefs?.setDouble(_kPeakingThreshold, clamped);
    notifyListeners();
  }

  void setPeakingColor(PeakingColorChoice value) {
    if (_peakingColor == value) return;
    _peakingColor = value;
    _prefs?.setInt(_kPeakingColor, value.index);
    notifyListeners();
  }

  void setLiveViewQuality(LiveViewQualityChoice value) {
    if (_liveViewQuality == value) return;
    _liveViewQuality = value;
    _prefs?.setInt(_kLiveViewQuality, value.index);
    notifyListeners();
  }
}
