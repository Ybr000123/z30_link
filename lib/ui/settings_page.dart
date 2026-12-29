import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/app_settings.dart';
import '../models/camera_models.dart';
import '../ptpip/nikon_z30_controller.dart';
import 'ios_theme.dart';

class SettingsPage extends StatefulWidget {
  final NikonZ30Controller controller;
  final AppSettings settings;

  const SettingsPage({
    super.key,
    required this.controller,
    required this.settings,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _hostController;

  @override
  void initState() {
    super.initState();
    _hostController = TextEditingController(text: widget.settings.cameraHost);
  }

  @override
  void dispose() {
    _hostController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final accent = IosPalette.accent(brightness);
    final sepColor = IosPalette.separator(brightness).withValues(alpha: 0.45);

    return ListenableBuilder(
      listenable: Listenable.merge([widget.controller, widget.settings]),
      builder: (context, _) {
        final settings = widget.settings;
        final ctrl = widget.controller;
        final logs = ctrl.logs;

        return SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 14),
                child: Text(
                  '设置',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: IosPalette.label(brightness),
                  ),
                ),
              ),

              // Appearance section
              _SectionTitle('外观主题', brightness),
              IosGroupedCard(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '显示模式',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: IosPalette.label(brightness),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: CupertinoSlidingSegmentedControl<AppThemeChoice>(
                            groupValue: settings.themeChoice,
                            backgroundColor: IosPalette.secondaryFill(brightness),
                            thumbColor: IosPalette.cardBackground(brightness),
                            onValueChanged: (value) {
                              if (value != null) settings.setThemeChoice(value);
                            },
                            children: {
                              AppThemeChoice.system: _segText('跟随系统', brightness),
                              AppThemeChoice.light: _segText('白天', brightness),
                              AppThemeChoice.dark: _segText('夜晚', brightness),
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 20),

              // Connection section (moved camera IP here)
              _SectionTitle('相机连接', brightness),
              IosGroupedCard(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: Row(
                      children: [
                        Text(
                          '相机 IP 地址',
                          style: TextStyle(
                            fontSize: 15,
                            color: IosPalette.label(brightness),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: CupertinoTextField(
                            controller: _hostController,
                            enabled: !ctrl.isConnected,
                            textAlign: TextAlign.right,
                            keyboardType: TextInputType.url,
                            placeholder: '192.168.1.1',
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            style: TextStyle(
                              fontSize: 14.5,
                              fontFamily: 'monospace',
                              color: IosPalette.label(brightness),
                            ),
                            decoration: BoxDecoration(
                              color: IosPalette.secondaryFill(brightness).withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            onChanged: (val) {
                              settings.setCameraHost(val);
                              ctrl.setHost(val);
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 0.5, indent: 14, color: sepColor),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(
                      children: [
                        Text(
                          '当前状态',
                          style: TextStyle(fontSize: 15, color: IosPalette.label(brightness)),
                        ),
                        const Spacer(),
                        Text(
                          ctrl.statusMessage,
                          style: TextStyle(
                            fontSize: 13.5,
                            color: ctrl.isConnected
                                ? IosPalette.iosGreen
                                : IosPalette.secondaryLabel(brightness),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 20),

              // Monitor Assist tuning
              _SectionTitle('监视器辅助参数', brightness),
              IosGroupedCard(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '图传画质/帧率平衡',
                                style: TextStyle(fontSize: 15, color: IosPalette.label(brightness)),
                              ),
                            ),
                            Text(
                              '${settings.liveViewCompressionLevel} / 5',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: accent,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '0 极速流畅 · 2 默认甜点 · 5 超清（2.4GHz 易波动）',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: IosPalette.secondaryLabel(brightness),
                          ),
                        ),
                        SizedBox(
                          width: double.infinity,
                          child: CupertinoSlider(
                            value: settings.liveViewCompressionLevel.toDouble(),
                            min: 0,
                            max: 5,
                            divisions: 5,
                            activeColor: accent,
                            onChanged: (v) {
                              settings.setLiveViewCompressionLevel(v.round());
                            },
                            onChangeEnd: (v) {
                              unawaited(ctrl.applyLiveViewCompressionLevel(v.round()));
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 0.5, indent: 14, color: sepColor),
                  _SwitchRow(
                    title: '竖屏铺满画面（无黑边）',
                    value: settings.fillPortrait,
                    brightness: brightness,
                    onChanged: settings.setFillPortrait,
                  ),
                  Divider(height: 0.5, indent: 14, color: sepColor),
                  _SwitchRow(
                    title: '横屏铺满全屏（无黑边）',
                    value: settings.fillLandscape,
                    brightness: brightness,
                    onChanged: settings.setFillLandscape,
                  ),
                  Divider(height: 0.5, indent: 14, color: sepColor),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              '斑马纹过曝阈值',
                              style: TextStyle(fontSize: 15, color: IosPalette.label(brightness)),
                            ),
                            const Spacer(),
                            Text(
                              '${(settings.zebraThreshold * 100).round()}%',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: accent,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                        SizedBox(
                          width: double.infinity,
                          child: CupertinoSlider(
                            value: settings.zebraThreshold,
                            min: 0.70,
                            max: 0.98,
                            activeColor: accent,
                            onChanged: settings.setZebraThreshold,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 0.5, indent: 14, color: sepColor),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              '峰值对焦阈值（越低越敏感）',
                              style: TextStyle(fontSize: 15, color: IosPalette.label(brightness)),
                            ),
                            const Spacer(),
                            Text(
                              settings.peakingThreshold.toStringAsFixed(2),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: accent,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                        SizedBox(
                          width: double.infinity,
                          child: CupertinoSlider(
                            value: settings.peakingThreshold,
                            min: 0.08,
                            max: 0.60,
                            activeColor: settings.peakingColor.color,
                            onChanged: settings.setPeakingThreshold,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 0.5, indent: 14, color: sepColor),
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Text(
                          '峰值颜色',
                          style: TextStyle(fontSize: 15, color: IosPalette.label(brightness)),
                        ),
                        const Spacer(),
                        Row(
                          children: PeakingColorChoice.values.map((choice) {
                            final selected = settings.peakingColor == choice;
                            return Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: GestureDetector(
                                onTap: () => settings.setPeakingColor(choice),
                                child: Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: choice.color,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: selected
                                          ? IosPalette.label(brightness)
                                          : Colors.transparent,
                                      width: 2.5,
                                    ),
                                  ),
                                  child: selected
                                      ? const Icon(
                                          CupertinoIcons.checkmark_alt,
                                          size: 15,
                                          color: Colors.black,
                                        )
                                      : null,
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 20),

              // Collapsed diagnostics & guide
              _SectionTitle('诊断与帮助', brightness),
              IosGroupedCard(
                children: [
                  Theme(
                    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      initiallyExpanded: false,
                      tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                      childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                      leading: Icon(CupertinoIcons.question_circle, color: accent, size: 21),
                      title: Text(
                        'Z30 连接速查指南',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: IosPalette.label(brightness),
                        ),
                      ),
                      children: [
                        _GuideStep('1', 'Z30 菜单 → 设定 → 连接至智能设备 → Wi-Fi 连接 → 建立 Wi-Fi 连接', brightness),
                        const SizedBox(height: 6),
                        _GuideStep('2', '关闭手机里的官方 SnapBridge，避免后台抢占连接', brightness),
                        const SizedBox(height: 6),
                        _GuideStep('3', 'iPhone 设置 → 无线局域网 → 连上 Z30 热点（无外网属正常）', brightness),
                        const SizedBox(height: 6),
                        _GuideStep('4', '回到本 App 点击「连接」（首次弹本地网络权限请点允许）', brightness),
                      ],
                    ),
                  ),
                  Divider(height: 0.5, indent: 14, color: sepColor),
                  Theme(
                    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      initiallyExpanded: false,
                      tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      leading: Icon(
                        CupertinoIcons.doc_text_search,
                        color: IosPalette.secondaryLabel(brightness),
                        size: 21,
                      ),
                      title: Row(
                        children: [
                          Text(
                            '诊断日志',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                              color: IosPalette.label(brightness),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: IosPalette.secondaryFill(brightness),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '${logs.length}',
                              style: TextStyle(
                                fontSize: 11,
                                color: IosPalette.secondaryLabel(brightness),
                              ),
                            ),
                          ),
                        ],
                      ),
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton.icon(
                              onPressed: logs.isEmpty
                                  ? null
                                  : () {
                                      unawaited(
                                        Clipboard.setData(
                                          ClipboardData(text: ctrl.exportLogsText()),
                                        ),
                                      );
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          behavior: SnackBarBehavior.floating,
                                          content: Text('已复制全部日志'),
                                          duration: Duration(seconds: 2),
                                        ),
                                      );
                                    },
                              icon: const Icon(CupertinoIcons.doc_on_doc, size: 15),
                              label: const Text('复制'),
                            ),
                            TextButton.icon(
                              onPressed: logs.isEmpty ? null : ctrl.clearLogs,
                              icon: const Icon(CupertinoIcons.trash, size: 15),
                              label: const Text('清空'),
                            ),
                          ],
                        ),
                        Container(
                          height: 220,
                          width: double.infinity,
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: brightness == Brightness.dark
                                ? const Color(0xFF0D0D0F)
                                : const Color(0xFFF5F5F7),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: logs.isEmpty
                              ? Center(
                                  child: Text(
                                    '暂无日志',
                                    style: TextStyle(
                                      color: IosPalette.secondaryLabel(brightness),
                                      fontSize: 12.5,
                                    ),
                                  ),
                                )
                              : ListView.builder(
                                  itemCount: logs.length,
                                  itemBuilder: (_, idx) {
                                    final entry = logs[logs.length - 1 - idx];
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 1.5),
                                      child: SelectableText(
                                        entry.toFormattedLine(),
                                        style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 11,
                                          color: _logColor(entry.level, brightness),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Center(
                child: Text(
                  'Z30 Link v0.5 · 尼康 Z30 无线监视与传图',
                  style: TextStyle(
                    fontSize: 12,
                    color: IosPalette.secondaryLabel(brightness),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _segText(String label, Brightness brightness) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: IosPalette.label(brightness),
        ),
      ),
    );
  }

  Color _logColor(LogLevel level, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    return switch (level) {
      LogLevel.info => isDark ? Colors.white70 : Colors.black87,
      LogLevel.tx => isDark ? const Color(0xFF64D2FF) : const Color(0xFF0055B3),
      LogLevel.rx => isDark ? const Color(0xFF30D158) : const Color(0xFF1B7A34),
      LogLevel.warn => isDark ? const Color(0xFFFFD60A) : const Color(0xFF9E6B00),
      LogLevel.error => IosPalette.iosRed,
    };
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  final Brightness brightness;

  const _SectionTitle(this.text, this.brightness);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 12, bottom: 7),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: IosPalette.secondaryLabel(brightness),
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  final String title;
  final bool value;
  final Brightness brightness;
  final ValueChanged<bool> onChanged;

  const _SwitchRow({
    required this.title,
    required this.value,
    required this.brightness,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(fontSize: 15, color: IosPalette.label(brightness)),
            ),
          ),
          CupertinoSwitch(
            value: value,
            activeTrackColor: IosPalette.iosGreen,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _GuideStep extends StatelessWidget {
  final String index;
  final String text;
  final Brightness brightness;

  const _GuideStep(this.index, this.text, this.brightness);

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 18,
          height: 18,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: IosPalette.accent(brightness),
            shape: BoxShape.circle,
          ),
          child: Text(
            index,
            style: const TextStyle(
              color: Colors.black,
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12.5,
              color: IosPalette.secondaryLabel(brightness),
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }
}
