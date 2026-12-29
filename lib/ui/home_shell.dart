import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../models/app_settings.dart';
import '../ptpip/nikon_z30_controller.dart';
import 'gallery_page.dart';
import 'ios_theme.dart';
import 'monitor_page.dart';
import 'settings_page.dart';

class HomeShell extends StatefulWidget {
  final NikonZ30Controller controller;
  final AppSettings settings;

  const HomeShell({
    super.key,
    required this.controller,
    required this.settings,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _currentIndex = 0;
  bool _isMonitorFullscreen = false;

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
    final brightness = Theme.of(context).brightness;
    final accent = IosPalette.accent(brightness);
    final isLandscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    final hideTabBar = _currentIndex == 0 && (_isMonitorFullscreen || isLandscape);

    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: [
          MonitorPage(
            controller: widget.controller,
            settings: widget.settings,
            isFullscreen: _isMonitorFullscreen,
            onFullscreenChanged: (full) {
              if (mounted) {
                setState(() => _isMonitorFullscreen = full);
              }
            },
          ),
          GalleryPage(controller: widget.controller),
          SettingsPage(
            controller: widget.controller,
            settings: widget.settings,
          ),
        ],
      ),
      bottomNavigationBar: hideTabBar
          ? null
          : CupertinoTabBar(
              currentIndex: _currentIndex,
              onTap: _onTabSelected,
              activeColor: accent,
              inactiveColor: IosPalette.secondaryLabel(brightness),
              backgroundColor: IosPalette.tabBarBackground(brightness),
              border: Border(
                top: BorderSide(
                  color: IosPalette.separator(brightness).withValues(alpha: 0.55),
                  width: 0.5,
                ),
              ),
              items: const [
                BottomNavigationBarItem(
                  icon: Icon(CupertinoIcons.viewfinder),
                  activeIcon: Icon(CupertinoIcons.viewfinder_circle_fill),
                  label: '监视器',
                ),
                BottomNavigationBarItem(
                  icon: Icon(CupertinoIcons.photo_on_rectangle),
                  activeIcon: Icon(CupertinoIcons.photo_fill_on_rectangle_fill),
                  label: '相册',
                ),
                BottomNavigationBarItem(
                  icon: Icon(CupertinoIcons.settings),
                  activeIcon: Icon(CupertinoIcons.settings_solid),
                  label: '设置',
                ),
              ],
            ),
    );
  }
}
