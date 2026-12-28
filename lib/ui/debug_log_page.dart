import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../models/camera_models.dart';
import '../ptpip/nikon_z30_controller.dart';

class DebugLogPage extends StatelessWidget {
  final NikonZ30Controller controller;

  const DebugLogPage({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final logs = controller.logs;
        return Column(
          children: [
            _buildQuickGuideCard(),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              child: Row(
                children: [
                  Text(
                    '协议日志 (${logs.length})',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: logs.isEmpty
                        ? null
                        : () async {
                            await Clipboard.setData(
                              ClipboardData(text: controller.exportLogsText()),
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('已复制全部日志，可直接粘贴发送诊断'),
                                  duration: Duration(seconds: 2),
                                ),
                              );
                            }
                          },
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('一键复制'),
                  ),
                  const SizedBox(width: 4),
                  TextButton.icon(
                    onPressed: logs.isEmpty ? null : controller.clearLogs,
                    icon: const Icon(Icons.delete_outline, size: 16),
                    label: const Text('清空'),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Colors.white12),
            Expanded(
              child: logs.isEmpty
                  ? const Center(
                      child: Text(
                        '暂无日志\n点击顶部「连接」后这里会实时显示握手与协议通信记录',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white38, fontSize: 13),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      itemCount: logs.length,
                      itemBuilder: (context, index) {
                        // Show newest at top
                        final entry = logs[logs.length - 1 - index];
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: SelectableText(
                            entry.toFormattedLine(),
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11.5,
                              color: _colorForLevel(entry.level),
                              height: 1.35,
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildQuickGuideCard() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Material(
        color: const Color(0xFF171B22),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Colors.white12),
        ),
        clipBehavior: Clip.antiAlias,
        child: Theme(
          data: ThemeData.dark().copyWith(dividerColor: Colors.transparent),
          child: const ExpansionTile(
            initiallyExpanded: true,
            tilePadding: EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            childrenPadding: EdgeInsets.fromLTRB(14, 0, 14, 12),
            title: Row(
              children: [
                Icon(Icons.tips_and_updates_outlined, color: Color(0xFFF5B800), size: 18),
                SizedBox(width: 8),
                Text(
                  '尼康 Z30 连接 4 步速查',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            children: [
              _GuideStep(index: '1', text: 'Z30 菜单 → 设定 → 连接至智能设备 → Wi-Fi 连接 → 建立 Wi-Fi 连接'),
              SizedBox(height: 6),
              _GuideStep(index: '2', text: '确保手机里的官方 SnapBridge 已关闭 / 断开蓝牙，防止抢连接'),
              SizedBox(height: 6),
              _GuideStep(index: '3', text: 'iPhone 系统设置 → Wi-Fi → 连接 Z30 热点（无网络属正常）'),
              SizedBox(height: 6),
              _GuideStep(index: '4', text: '回到本 App 点「连接」（首次会弹本地网络权限，请点“允许”）'),
            ],
          ),
        ),
      ),
    );
  }

  Color _colorForLevel(LogLevel level) {
    switch (level) {
      case LogLevel.info:
        return Colors.white70;
      case LogLevel.tx:
        return const Color(0xFF64B5F6);
      case LogLevel.rx:
        return const Color(0xFF81C784);
      case LogLevel.warn:
        return const Color(0xFFFFD54F);
      case LogLevel.error:
        return const Color(0xFFEF5350);
    }
  }
}

class _GuideStep extends StatelessWidget {
  final String index;
  final String text;

  const _GuideStep({required this.index, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 18,
          height: 18,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: Color(0xFFF5B800),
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
            style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.35),
          ),
        ),
      ],
    );
  }
}
