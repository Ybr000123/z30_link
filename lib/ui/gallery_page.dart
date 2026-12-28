import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';

import '../models/camera_models.dart';
import '../ptpip/nikon_z30_controller.dart';

class GalleryPage extends StatefulWidget {
  final NikonZ30Controller controller;

  const GalleryPage({super.key, required this.controller});

  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<GalleryPage> {
  static const Color _nikonYellow = Color(0xFFF5B800);

  final Set<int> _selectedHandles = {};
  MediaKind? _filter;

  List<PhotoItem> _filtered(List<PhotoItem> all) {
    if (_filter == null) return all;
    return all.where((e) => e.kind == _filter).toList();
  }

  Future<void> _downloadAndSave(List<PhotoItem> items, {bool shareOnly = false}) async {
    if (items.isEmpty || widget.controller.isDownloading) return;

    final downloadedFiles = <File>[];
    for (final item in items) {
      final file = await widget.controller.downloadMediaToFile(item);
      if (file == null) continue;
      downloadedFiles.add(file);

      if (!shareOnly && (item.kind == MediaKind.jpeg || item.kind == MediaKind.video)) {
        try {
          if (item.kind == MediaKind.video) {
            await Gal.putVideo(file.path, album: 'Nikon Z30');
          } else {
            await Gal.putImage(file.path, album: 'Nikon Z30');
          }
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('保存到相册失败 (${item.filename}): $e')),
            );
          }
        }
      }
    }

    if (!mounted) return;
    if (downloadedFiles.isEmpty) return;

    if (shareOnly || items.any((e) => e.kind == MediaKind.raw || e.kind == MediaKind.other)) {
      await SharePlus.instance.share(
        ShareParams(
          files: downloadedFiles.map((f) => XFile(f.path)).toList(),
          text: '来自尼康 Z30',
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已保存 ${downloadedFiles.length} 个文件到 iPhone 相册「Nikon Z30」'),
          backgroundColor: const Color(0xFF2E7D32),
        ),
      );
    }

    setState(() {
      _selectedHandles.clear();
    });
  }

  Future<void> _openItemSheet(PhotoItem item) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF171B22),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _TypeBadge(label: item.typeBadge, kind: item.kind),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item.filename,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      item.formattedSize,
                      style: const TextStyle(color: Colors.white54, fontSize: 13),
                    ),
                  ],
                ),
                if (item.width > 0 && item.height > 0) ...[
                  const SizedBox(height: 6),
                  Text(
                    '分辨率: ${item.width} × ${item.height}',
                    style: const TextStyle(color: Colors.white54, fontSize: 12.5),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    if (item.kind == MediaKind.jpeg || item.kind == MediaKind.video)
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            unawaited(_downloadAndSave([item]));
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: _nikonYellow,
                            foregroundColor: Colors.black,
                          ),
                          icon: const Icon(Icons.save_alt),
                          label: const Text('存入系统相册'),
                        ),
                      ),
                    if (item.kind == MediaKind.jpeg || item.kind == MediaKind.video)
                      const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          unawaited(_downloadAndSave([item], shareOnly: true));
                        },
                        icon: const Icon(Icons.ios_share),
                        label: Text(item.kind == MediaKind.raw ? '下载并存文件/分享' : '分享原文件'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final visible = _filtered(ctrl.photos);
        final selectedItems = ctrl.photos
            .where((e) => _selectedHandles.contains(e.handle))
            .toList();

        return SafeArea(
          bottom: false,
          child: Column(
            children: [
              // Top bar
              Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                decoration: const BoxDecoration(
                  color: Color(0xFF14181F),
                  border: Border(bottom: BorderSide(color: Colors.white12)),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Text(
                          '相机相册 (${visible.length})',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        if (_selectedHandles.isNotEmpty)
                          TextButton(
                            onPressed: () => setState(() => _selectedHandles.clear()),
                            child: Text('取消 (${_selectedHandles.length})'),
                          ),
                        FilledButton.icon(
                          onPressed: ctrl.isConnected && !ctrl.isLoadingGallery && !ctrl.isDownloading
                              ? () => unawaited(ctrl.loadGallery())
                              : null,
                          style: FilledButton.styleFrom(
                            backgroundColor: _nikonYellow,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            minimumSize: const Size(0, 34),
                          ),
                          icon: const Icon(Icons.refresh, size: 17),
                          label: const Text('刷新', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _FilterChip(
                            label: '全部',
                            selected: _filter == null,
                            onTap: () => setState(() => _filter = null),
                          ),
                          const SizedBox(width: 6),
                          _FilterChip(
                            label: 'JPG',
                            selected: _filter == MediaKind.jpeg,
                            onTap: () => setState(() => _filter = MediaKind.jpeg),
                          ),
                          const SizedBox(width: 6),
                          _FilterChip(
                            label: 'RAW',
                            selected: _filter == MediaKind.raw,
                            onTap: () => setState(() => _filter = MediaKind.raw),
                          ),
                          const SizedBox(width: 6),
                          _FilterChip(
                            label: '视频',
                            selected: _filter == MediaKind.video,
                            onTap: () => setState(() => _filter = MediaKind.video),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (ctrl.isDownloading)
                Container(
                  color: const Color(0xFF1D222B),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ctrl.downloadStatus,
                        style: const TextStyle(fontSize: 12.5, color: _nikonYellow),
                      ),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: ctrl.downloadProgress > 0 ? ctrl.downloadProgress : null,
                        color: _nikonYellow,
                        backgroundColor: Colors.white12,
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: !ctrl.isConnected
                    ? const Center(
                        child: Text(
                          '请先在「监视器」页连接尼康 Z30',
                          style: TextStyle(color: Colors.white54),
                        ),
                      )
                    : ctrl.isLoadingGallery
                        ? const Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CircularProgressIndicator(color: _nikonYellow),
                                SizedBox(height: 12),
                                Text(
                                  '正在读取相机存储卡文件列表...',
                                  style: TextStyle(color: Colors.white54, fontSize: 13),
                                ),
                              ],
                            ),
                          )
                        : visible.isEmpty
                            ? Center(
                                child: TextButton.icon(
                                  onPressed: () => unawaited(ctrl.loadGallery()),
                                  icon: const Icon(Icons.cloud_download_outlined),
                                  label: const Text('点击读取 SD 卡照片与视频'),
                                ),
                              )
                            : GridView.builder(
                                padding: const EdgeInsets.all(6),
                                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 3,
                                  crossAxisSpacing: 6,
                                  mainAxisSpacing: 6,
                                ),
                                itemCount: visible.length,
                                itemBuilder: (_, idx) {
                                  final item = visible[idx];
                                  final isSelected = _selectedHandles.contains(item.handle);
                                  return GestureDetector(
                                    onTap: () {
                                      if (_selectedHandles.isNotEmpty) {
                                        setState(() {
                                          if (isSelected) {
                                            _selectedHandles.remove(item.handle);
                                          } else {
                                            _selectedHandles.add(item.handle);
                                          }
                                        });
                                      } else {
                                        unawaited(_openItemSheet(item));
                                      }
                                    },
                                    onLongPress: () {
                                      setState(() {
                                        if (isSelected) {
                                          _selectedHandles.remove(item.handle);
                                        } else {
                                          _selectedHandles.add(item.handle);
                                        }
                                      });
                                    },
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF171B22),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: isSelected ? _nikonYellow : Colors.white12,
                                          width: isSelected ? 2.5 : 1,
                                        ),
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          if (item.thumbnail != null)
                                            Image.memory(
                                              item.thumbnail!,
                                              fit: BoxFit.cover,
                                              gaplessPlayback: true,
                                            )
                                          else
                                            Center(
                                              child: Icon(
                                                item.kind == MediaKind.video
                                                    ? Icons.videocam_outlined
                                                    : Icons.image_outlined,
                                                color: Colors.white24,
                                                size: 28,
                                              ),
                                            ),
                                          Positioned(
                                            top: 4,
                                            left: 4,
                                            child: _TypeBadge(
                                              label: item.typeBadge,
                                              kind: item.kind,
                                            ),
                                          ),
                                          if (isSelected)
                                            const Positioned(
                                              top: 4,
                                              right: 4,
                                              child: CircleAvatar(
                                                radius: 10,
                                                backgroundColor: _nikonYellow,
                                                child: Icon(
                                                  Icons.check,
                                                  size: 13,
                                                  color: Colors.black,
                                                ),
                                              ),
                                            )
                                          else if (item.isDownloaded)
                                            const Positioned(
                                              top: 4,
                                              right: 4,
                                              child: Icon(
                                                Icons.check_circle,
                                                color: Colors.greenAccent,
                                                size: 16,
                                              ),
                                            ),
                                          Positioned(
                                            left: 0,
                                            right: 0,
                                            bottom: 0,
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 5,
                                                vertical: 2,
                                              ),
                                              color: Colors.black54,
                                              child: Text(
                                                item.formattedSize,
                                                maxLines: 1,
                                                textAlign: TextAlign.right,
                                                style: const TextStyle(
                                                  color: Colors.white70,
                                                  fontSize: 10,
                                                  fontFamily: 'monospace',
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
              ),
              if (selectedItems.isNotEmpty)
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                  color: const Color(0xFF171B22),
                  child: Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: ctrl.isDownloading
                              ? null
                              : () => unawaited(_downloadAndSave(selectedItems)),
                          style: FilledButton.styleFrom(
                            backgroundColor: _nikonYellow,
                            foregroundColor: Colors.black,
                          ),
                          icon: const Icon(Icons.download),
                          label: Text('批量下载已选 (${selectedItems.length})'),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _TypeBadge extends StatelessWidget {
  final String label;
  final MediaKind kind;

  const _TypeBadge({required this.label, required this.kind});

  @override
  Widget build(BuildContext context) {
    final bg = switch (kind) {
      MediaKind.raw => const Color(0xFF6A1B9A),
      MediaKind.video => const Color(0xFFC62828),
      MediaKind.jpeg => const Color(0xFF1565C0),
      MediaKind.other => Colors.grey.shade800,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: bg.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 9.5,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: selected,
      selectedColor: const Color(0xFFF5B800).withValues(alpha: 0.25),
      labelStyle: TextStyle(
        color: selected ? const Color(0xFFF5B800) : Colors.white70,
        fontWeight: selected ? FontWeight.bold : FontWeight.normal,
      ),
      visualDensity: VisualDensity.compact,
      onSelected: (_) => onTap(),
    );
  }
}
