import 'dart:async';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../models/camera_models.dart';
import '../ptpip/nikon_z30_controller.dart';
import 'ios_theme.dart';

class GalleryPage extends StatefulWidget {
  final NikonZ30Controller controller;

  const GalleryPage({super.key, required this.controller});

  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<GalleryPage> {
  final Set<int> _selectedHandles = {};
  int _filterSegment = 0; // 0=全部 1=JPG 2=RAW 3=视频

  MediaKind? get _filterKind => switch (_filterSegment) {
        1 => MediaKind.jpeg,
        2 => MediaKind.raw,
        3 => MediaKind.video,
        _ => null,
      };

  List<PhotoItem> _filtered(List<PhotoItem> all) {
    final kind = _filterKind;
    if (kind == null) return all;
    return all.where((e) => e.kind == kind).toList();
  }

  Future<void> _downloadAndSave(
    List<PhotoItem> items, {
    bool fastPreview = false,
    bool shareOnly = false,
  }) async {
    if (items.isEmpty || widget.controller.isDownloading) return;

    final downloadedFiles = <File>[];
    var savedToAlbum = 0;
    for (final item in items) {
      final file = fastPreview
          ? await widget.controller.downloadFastPreviewToFile(item)
          : await widget.controller.downloadMediaToFile(item);
      if (file == null) continue;
      downloadedFiles.add(file);

      final isJpgOut = file.path.toLowerCase().endsWith('.jpg') ||
          file.path.toLowerCase().endsWith('.jpeg');
      final isVideoOut = item.kind == MediaKind.video && !fastPreview;
      if (!shareOnly && (isJpgOut || isVideoOut)) {
        try {
          if (isVideoOut) {
            await Gal.putVideo(file.path, album: 'Nikon Z30');
          } else {
            await Gal.putImage(file.path, album: 'Nikon Z30');
          }
          savedToAlbum++;
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('保存到相册失败 (${item.filename}): $e')),
            );
          }
        }
      }
    }

    if (!mounted || downloadedFiles.isEmpty) return;

    final needsShareSheet = shareOnly ||
        (!fastPreview &&
            items.any((e) => e.kind == MediaKind.raw || e.kind == MediaKind.other));
    if (needsShareSheet) {
      await SharePlus.instance.share(
        ShareParams(
          files: downloadedFiles.map((f) => XFile(f.path)).toList(),
          text: '来自尼康 Z30',
        ),
      );
    } else if (savedToAlbum > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            fastPreview
                ? '⚡ 已秒传 $savedToAlbum 张 (2MP) 到相册「Nikon Z30」'
                : '已保存 $savedToAlbum 个原图文件到相册「Nikon Z30」',
          ),
          backgroundColor: IosPalette.iosGreen,
        ),
      );
    }

    setState(() {
      _selectedHandles.clear();
    });
  }

  Future<void> _openItemSheet(PhotoItem item) async {
    final brightness = Theme.of(context).brightness;
    final accent = IosPalette.accent(brightness);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: IosPalette.cardBackground(brightness),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: IosPalette.separator(brightness),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  children: [
                    _TypeBadge(label: item.typeBadge, kind: item.kind),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item.filename,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: IosPalette.label(brightness),
                        ),
                      ),
                    ),
                    Text(
                      item.formattedSize,
                      style: TextStyle(
                        color: IosPalette.secondaryLabel(brightness),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
                if (item.width > 0 && item.height > 0) ...[
                  const SizedBox(height: 6),
                  Text(
                    '分辨率: ${item.width} × ${item.height}',
                    style: TextStyle(
                      color: IosPalette.secondaryLabel(brightness),
                      fontSize: 12.5,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    if (item.kind == MediaKind.jpeg || item.kind == MediaKind.raw)
                      Expanded(
                        child: CupertinoButton(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          color: accent,
                          borderRadius: BorderRadius.circular(12),
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            unawaited(_downloadAndSave([item], fastPreview: true));
                          },
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(CupertinoIcons.bolt_fill, color: Colors.black, size: 17),
                              SizedBox(width: 4),
                              Text(
                                '极速秒传 2MP',
                                style: TextStyle(color: Colors.black, fontWeight: FontWeight.w700, fontSize: 13.5),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (item.kind == MediaKind.jpeg || item.kind == MediaKind.raw)
                      const SizedBox(width: 10),
                    Expanded(
                      child: CupertinoButton(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        color: item.kind == MediaKind.video
                            ? accent
                            : IosPalette.secondaryFill(brightness),
                        borderRadius: BorderRadius.circular(12),
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          unawaited(_downloadAndSave([item], fastPreview: false));
                        },
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              CupertinoIcons.arrow_down_to_line,
                              color: item.kind == MediaKind.video
                                  ? Colors.black
                                  : IosPalette.label(brightness),
                              size: 16,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              item.kind == MediaKind.raw
                                  ? '下载原图 RAW'
                                  : (item.kind == MediaKind.video ? '保存视频' : '下载原图'),
                              style: TextStyle(
                                color: item.kind == MediaKind.video
                                    ? Colors.black
                                    : IosPalette.label(brightness),
                                fontWeight: FontWeight.w600,
                                fontSize: 13.5,
                              ),
                            ),
                          ],
                        ),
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
    final brightness = Theme.of(context).brightness;
    final accent = IosPalette.accent(brightness);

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
              // iOS header
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 14, 10),
                decoration: BoxDecoration(
                  color: IosPalette.headerBackground(brightness),
                  border: Border(
                    bottom: BorderSide(
                      color: IosPalette.separator(brightness).withValues(alpha: 0.45),
                      width: 0.5,
                    ),
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Text(
                          '相册',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: IosPalette.label(brightness),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          ctrl.totalPhotoHandlesCount > 0
                              ? '${visible.length}/${ctrl.totalPhotoHandlesCount}'
                              : '${visible.length}',
                          style: TextStyle(
                            fontSize: 13,
                            color: IosPalette.secondaryLabel(brightness),
                          ),
                        ),
                        const Spacer(),
                        if (_selectedHandles.isNotEmpty)
                          CupertinoButton(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            minimumSize: const Size(0, 32),
                            onPressed: () => setState(() => _selectedHandles.clear()),
                            child: Text('取消 (${_selectedHandles.length})', style: TextStyle(color: accent, fontSize: 14)),
                          ),
                        CupertinoButton(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          minimumSize: const Size(0, 32),
                          color: accent,
                          borderRadius: BorderRadius.circular(16),
                          onPressed: ctrl.isConnected && !ctrl.isLoadingGallery && !ctrl.isDownloading
                              ? () => unawaited(ctrl.loadGallery())
                              : null,
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(CupertinoIcons.refresh, size: 15, color: Colors.black),
                              SizedBox(width: 4),
                              Text('刷新', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.black)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: CupertinoSlidingSegmentedControl<int>(
                        groupValue: _filterSegment,
                        backgroundColor: IosPalette.secondaryFill(brightness),
                        thumbColor: IosPalette.cardBackground(brightness),
                        onValueChanged: (v) {
                          if (v != null) setState(() => _filterSegment = v);
                        },
                        children: {
                          0: _segLabel('全部', brightness),
                          1: _segLabel('JPG', brightness),
                          2: _segLabel('RAW', brightness),
                          3: _segLabel('视频', brightness),
                        },
                      ),
                    ),
                  ],
                ),
              ),

              if (ctrl.isDownloading)
                Container(
                  color: IosPalette.cardBackground(brightness),
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              ctrl.downloadStatus,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: accent,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: ctrl.downloadProgress > 0 ? ctrl.downloadProgress : null,
                          minHeight: 5,
                          color: accent,
                          backgroundColor: IosPalette.secondaryFill(brightness),
                        ),
                      ),
                    ],
                  ),
                ),

              Expanded(
                child: !ctrl.isConnected
                    ? Center(
                        child: Text(
                          '请先在「监视器」页连接尼康 Z30',
                          style: TextStyle(color: IosPalette.secondaryLabel(brightness)),
                        ),
                      )
                    : ctrl.isLoadingGallery
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CupertinoActivityIndicator(radius: 14, color: accent),
                                const SizedBox(height: 12),
                                Text(
                                  '正在读取最新照片...',
                                  style: TextStyle(
                                    color: IosPalette.secondaryLabel(brightness),
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : visible.isEmpty
                            ? Center(
                                child: CupertinoButton(
                                  onPressed: () => unawaited(ctrl.loadGallery()),
                                  child: Text(
                                    '点击读取 SD 卡照片与视频',
                                    style: TextStyle(color: accent, fontWeight: FontWeight.w600),
                                  ),
                                ),
                              )
                            : CustomScrollView(
                                slivers: [
                                  SliverPadding(
                                    padding: const EdgeInsets.all(6),
                                    sliver: SliverGrid(
                                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                        crossAxisCount: 3,
                                        crossAxisSpacing: 5,
                                        mainAxisSpacing: 5,
                                      ),
                                      delegate: SliverChildBuilderDelegate(
                                        (_, idx) => _buildPhotoTile(visible[idx], brightness, accent),
                                        childCount: visible.length,
                                      ),
                                    ),
                                  ),
                                  if (ctrl.hasMorePhotos)
                                    SliverToBoxAdapter(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 14),
                                        child: Center(
                                          child: ctrl.isLoadingMoreGallery
                                              ? CupertinoActivityIndicator(color: accent)
                                              : CupertinoButton(
                                                  color: IosPalette.secondaryFill(brightness),
                                                  borderRadius: BorderRadius.circular(18),
                                                  padding: const EdgeInsets.symmetric(
                                                    horizontal: 20,
                                                    vertical: 8,
                                                  ),
                                                  onPressed: () => unawaited(ctrl.loadMoreGallery()),
                                                  child: Text(
                                                    '加载更多（剩余 ${ctrl.totalPhotoHandlesCount - ctrl.photos.length} 项）',
                                                    style: TextStyle(
                                                      color: IosPalette.label(brightness),
                                                      fontSize: 13,
                                                      fontWeight: FontWeight.w600,
                                                    ),
                                                  ),
                                                ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
              ),

              if (selectedItems.isNotEmpty)
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                  decoration: BoxDecoration(
                    color: IosPalette.cardBackground(brightness),
                    border: Border(
                      top: BorderSide(
                        color: IosPalette.separator(brightness).withValues(alpha: 0.45),
                        width: 0.5,
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: CupertinoButton(
                          color: accent,
                          borderRadius: BorderRadius.circular(12),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          onPressed: ctrl.isDownloading
                              ? null
                              : () => unawaited(_downloadAndSave(selectedItems, fastPreview: true)),
                          child: Text(
                            '⚡ 秒传 2MP (${selectedItems.length})',
                            style: const TextStyle(
                              color: Colors.black,
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: CupertinoButton(
                          color: IosPalette.secondaryFill(brightness),
                          borderRadius: BorderRadius.circular(12),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          onPressed: ctrl.isDownloading
                              ? null
                              : () => unawaited(_downloadAndSave(selectedItems, fastPreview: false)),
                          child: Text(
                            '下载原图 (${selectedItems.length})',
                            style: TextStyle(
                              color: IosPalette.label(brightness),
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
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

  Widget _segLabel(String text, Brightness brightness) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: IosPalette.label(brightness),
        ),
      ),
    );
  }

  Widget _buildPhotoTile(PhotoItem item, Brightness brightness, Color accent) {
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
          color: IosPalette.cardBackground(brightness),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? accent : IosPalette.separator(brightness).withValues(alpha: 0.3),
            width: isSelected ? 2.5 : 0.6,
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
                  item.kind == MediaKind.video ? CupertinoIcons.video_camera : CupertinoIcons.photo,
                  color: IosPalette.secondaryLabel(brightness).withValues(alpha: 0.5),
                  size: 26,
                ),
              ),
            Positioned(
              top: 5,
              left: 5,
              child: _TypeBadge(label: item.typeBadge, kind: item.kind),
            ),
            if (isSelected)
              Positioned(
                top: 5,
                right: 5,
                child: CircleAvatar(
                  radius: 10,
                  backgroundColor: accent,
                  child: const Icon(CupertinoIcons.checkmark_alt, size: 13, color: Colors.black),
                ),
              )
            else if (item.isDownloaded)
              const Positioned(
                top: 5,
                right: 5,
                child: Icon(CupertinoIcons.check_mark_circled_solid, color: IosPalette.iosGreen, size: 17),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                color: Colors.black.withValues(alpha: 0.45),
                child: Text(
                  item.formattedSize,
                  maxLines: 1,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 9.5,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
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
      MediaKind.raw => const Color(0xFF7B1FA2),
      MediaKind.video => IosPalette.iosRed,
      MediaKind.jpeg => IosPalette.iosBlue,
      MediaKind.other => const Color(0xFF636366),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: bg.withValues(alpha: 0.90),
        borderRadius: BorderRadius.circular(5),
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
