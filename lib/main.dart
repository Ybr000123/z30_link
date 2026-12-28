import 'package:material_ui/material_ui.dart';

import 'ptpip/nikon_z30_controller.dart';
import 'ui/home_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Z30LinkApp());
}

class Z30LinkApp extends StatefulWidget {
  const Z30LinkApp({super.key});

  @override
  State<Z30LinkApp> createState() => _Z30LinkAppState();
}

class _Z30LinkAppState extends State<Z30LinkApp> {
  final NikonZ30Controller _controller = NikonZ30Controller();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const nikonYellow = Color(0xFFF5B800);
    return MaterialApp(
      title: 'Z30 Link',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0D0F12),
        colorScheme: ColorScheme.fromSeed(
          seedColor: nikonYellow,
          brightness: Brightness.dark,
        ).copyWith(
          primary: nikonYellow,
          surface: const Color(0xFF14181F),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF14181F),
          elevation: 0,
        ),
      ),
      home: HomeShell(controller: _controller),
    );
  }
}
