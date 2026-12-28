import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../ptpip/nikon_z30_controller.dart';
import 'debug_log_page.dart';
import 'gallery_page.dart';
import 'monitor_page.dart';

class HomeShell extends StatefulWidget {
  final NikonZ30Controller controller;

  const HomeShell({super.key, required this.controller});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.controller.handleAppResumed());
    }
  }

  void _onTabSelected(int index) {
    if (_currentIndex == index) return;
    setState(() {
      _currentIndex = index;
    });
    // Pause LiveView automatically when browsing gallery to free 2.4GHz bandwidth
    unawaited(widget.controller.setLiveViewPausedForGallery(index == 1));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: [
          MonitorPage(controller: widget.controller),
          GalleryPage(controller: widget.controller),
          SafeArea(
            bottom: false,
            child: DebugLogPage(controller: widget.controller),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: _onTabSelected,
        backgroundColor: const Color(0xFF12151B),
        indicatorColor: const Color(0xFFF5B800).withValues(alpha: 0.2),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.live_tv_outlined),
            selectedIcon: Icon(Icons.live_tv, color: Color(0xFFF5B800)),
            label: '监视器',
          ),
          NavigationDestination(
            icon: Icon(Icons.photo_library_outlined),
            selectedIcon: Icon(Icons.photo_library, color: Color(0xFFF5B800)),
            label: '相册传图',
          ),
          NavigationDestination(
            icon: Icon(Icons.terminal_outlined),
            selectedIcon: Icon(Icons.terminal, color: Color(0xFFF5B800)),
            label: '诊断日志',
          ),
        ],
      ),
    );
  }
}
