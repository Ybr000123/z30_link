import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'models/app_settings.dart';
import 'ptpip/nikon_z30_controller.dart';
import 'ui/home_shell.dart';
import 'ui/ios_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]),
  );
  runApp(const Z30LinkApp());
}

class Z30LinkApp extends StatefulWidget {
  const Z30LinkApp({super.key});

  @override
  State<Z30LinkApp> createState() => _Z30LinkAppState();
}

class _Z30LinkAppState extends State<Z30LinkApp> {
  final NikonZ30Controller _controller = NikonZ30Controller();
  final AppSettings _settings = AppSettings();

  @override
  void initState() {
    super.initState();
    unawaited(_initSettings());
  }

  Future<void> _initSettings() async {
    await _settings.load();
    _controller.setHost(_settings.cameraHost);
    unawaited(_controller.applyLiveViewQuality(_settings.liveViewQuality, restartIfRunning: false));
  }

  @override
  void dispose() {
    _controller.dispose();
    _settings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _settings,
      builder: (context, _) {
        final mode = switch (_settings.themeChoice) {
          AppThemeChoice.system => ThemeMode.system,
          AppThemeChoice.light => ThemeMode.light,
          AppThemeChoice.dark => ThemeMode.dark,
        };
        return MaterialApp(
          title: 'Z30 Link',
          debugShowCheckedModeBanner: false,
          themeMode: mode,
          theme: IosTheme.light(),
          darkTheme: IosTheme.dark(),
          home: HomeShell(
            controller: _controller,
            settings: _settings,
          ),
        );
      },
    );
  }
}
