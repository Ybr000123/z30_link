import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:z30_link/main.dart';
import 'package:z30_link/ui/settings_page.dart';

void main() {
  testWidgets('Z30 Link v0.2 portrait layout hides IP and collapses diagnostics in Settings', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const Z30LinkApp());
    await tester.pump();

    // Bottom tabs: 监视器 / 相册 / 设置
    expect(find.text('监视器'), findsOneWidget);
    expect(find.text('相册'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);

    // Camera IP input is hidden from the main monitor view
    expect(find.text('相机 IP 地址'), findsNothing);
    expect(find.text('192.168.1.1'), findsNothing);
    expect(find.text('直方图'), findsOneWidget);
    expect(find.text('斑马纹'), findsOneWidget);
    expect(find.text('峰值'), findsOneWidget);
    expect(find.text('横屏全屏'), findsOneWidget);

    // Switch to Settings tab
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();

    expect(find.text('外观主题'), findsOneWidget);
    expect(find.text('白天'), findsOneWidget);
    expect(find.text('夜晚'), findsOneWidget);
    expect(find.text('相机 IP 地址'), findsOneWidget);

    // Diagnostics log is present (below the fold) and collapsed by default
    final settingsScrollable = find.descendant(
      of: find.byType(SettingsPage),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('诊断日志'),
      200,
      scrollable: settingsScrollable.first,
    );
    expect(find.text('诊断日志'), findsOneWidget);
    expect(find.text('暂无日志'), findsNothing);
  });

  testWidgets('Z30 Link v0.2 landscape auto-enters fullscreen and hides tab bar', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const Z30LinkApp());
    await tester.pump();

    // Tab bar is hidden in landscape fullscreen monitor mode
    expect(find.text('监视器'), findsNothing);
    expect(find.text('退出'), findsOneWidget);
    expect(find.text('直方图'), findsOneWidget);
    expect(find.text('斑马纹'), findsOneWidget);
    expect(find.text('峰值'), findsOneWidget);
  });
}
