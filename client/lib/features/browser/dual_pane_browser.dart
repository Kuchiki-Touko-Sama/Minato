import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/elf/elf_inspector.dart';
import '../../core/protocol/models.dart';
import '../../core/theme/mandara_theme.dart';
import '../../shared/formatters.dart';
import '../../shared/mandara_widgets.dart';
import 'browser_controller.dart';

class DualPaneBrowser extends StatefulWidget {
  const DualPaneBrowser({
    super.key,
    required this.controller,
    required this.connected,
    required this.reduceMotion,
    required this.onUploadFile,
    required this.onUploadDroppedPaths,
    required this.onDownloadFile,
    required this.onCompareVerify,
    required this.onRunRemote,
    required this.onLoadKernelModule,
    required this.onChmodExec,
    required this.onError,
  });

  final BrowserController controller;
  final bool connected;
  final bool reduceMotion;
  final ValueChanged<LocalFileItem> onUploadFile;
  final ValueChanged<List<String>> onUploadDroppedPaths;
  final ValueChanged<RemoteFileItem> onDownloadFile;
  final VoidCallback onCompareVerify;
  final ValueChanged<RemoteFileItem> onRunRemote;
  final ValueChanged<String> onLoadKernelModule;
  final ValueChanged<RemoteFileItem> onChmodExec;
  final ValueChanged<String> onError;

  @override
  State<DualPaneBrowser> createState() => _DualPaneBrowserState();
}

class _DualPaneBrowserState extends State<DualPaneBrowser> {
  double _splitRatio = 0.5;
  bool _hoverDivider = false;
  bool _isDraggingDrop = false;

  late final TextEditingController _localAddrCtrl;
  late final TextEditingController _remoteAddrCtrl;
  String _lastLocalPath = '';
  String _lastRemotePath = '';

  @override
  void initState() {
    super.initState();
    _localAddrCtrl = TextEditingController(text: widget.controller.localPath);
    _remoteAddrCtrl = TextEditingController(text: widget.controller.remotePath);
    _lastLocalPath = widget.controller.localPath;
    _lastRemotePath = widget.controller.remotePath;
    widget.controller.addListener(_syncAddressBars);
  }

  @override
  void didUpdateWidget(covariant DualPaneBrowser oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_syncAddressBars);
      widget.controller.addListener(_syncAddressBars);
    }
  }

  void _syncAddressBars() {
    if (widget.controller.localPath != _lastLocalPath) {
      _lastLocalPath = widget.controller.localPath;
      _localAddrCtrl.text = _lastLocalPath;
    }
    if (widget.controller.remotePath != _lastRemotePath) {
      _lastRemotePath = widget.controller.remotePath;
      _remoteAddrCtrl.text = _lastRemotePath;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncAddressBars);
    _localAddrCtrl.dispose();
    _remoteAddrCtrl.dispose();
    super.dispose();
  }

  Future<void> _newLocalFolder() async {
    final name = await showInputDialog(
      context,
      title: '新建本地文件夹',
      hint: '输入文件夹名称',
    );
    if (name == null) return;
    try {
      await widget.controller.createLocalDir(name);
    } catch (e) {
      widget.onError('新建本地文件夹失败: $e');
    }
  }

  Future<void> _addRemoteBookmark() async {
    final path = await showInputDialog(
      context,
      title: '添加远端快捷目录书签',
      hint: '输入 POSIX 路径（例如 /opt/lab）',
      initialValue: widget.controller.remotePath,
      confirmLabel: '添加',
    );
    if (path == null) return;
    if (path.contains(r'\')) {
      widget.onError('远端书签路径请使用 "/" 分隔符，禁止使用反斜杠 "\\"');
      return;
    }
    widget.controller.addRemoteBookmark(path);
  }

  Future<void> _showBookmarkContextMenu(Offset pos, String bookmark) async {
    if (bookmark == '/') return;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(pos.dx, pos.dy, pos.dx, pos.dy),
      items: const [
        PopupMenuItem(value: 'delete', child: Text('删除此书签')),
      ],
    );
    if (choice == 'delete') {
      widget.controller.removeRemoteBookmark(bookmark);
    }
  }

  Future<void> _newRemoteFolder() async {
    final name = await showInputDialog(
      context,
      title: '新建远端目录',
      hint: '输入目录名称（POSIX）',
    );
    if (name == null) return;
    try {
      await widget.controller.createRemoteDir(name);
    } catch (e) {
      widget.onError('新建远端目录失败: $e');
    }
  }

  Future<void> _renameLocal(LocalFileItem item) async {
    final name = await showInputDialog(
      context,
      title: '重命名本地项',
      hint: '输入新名称',
      initialValue: item.name,
    );
    if (name == null || name == item.name) return;
    try {
      await widget.controller.renameLocal(item, name);
    } catch (e) {
      widget.onError('重命名失败: $e');
    }
  }

  Future<void> _renameRemote(RemoteFileItem item) async {
    final name = await showInputDialog(
      context,
      title: '重命名远端项',
      hint: '输入新名称',
      initialValue: item.name,
    );
    if (name == null || name == item.name) return;
    try {
      await widget.controller.renameRemote(item, name);
    } catch (e) {
      widget.onError('重命名远端项失败: $e');
    }
  }

  Future<void> _deleteLocal(LocalFileItem item) async {
    final ok = await showConfirmDialog(
      context,
      title: '确认删除本地${item.isDir ? "文件夹" : "文件"}',
      message: '确定删除 "${item.name}" 吗？该操作不可恢复。',
      confirmLabel: '删除',
    );
    if (!ok) return;
    try {
      await widget.controller.deleteLocal(item);
    } catch (e) {
      widget.onError('删除失败: $e');
    }
  }

  Future<void> _deleteRemote(RemoteFileItem item) async {
    final ok = await showConfirmDialog(
      context,
      title: '确认删除远端${item.isDir ? "目录" : "文件"}',
      message: '确定删除 RK3588 上的 "${posixJoin(widget.controller.remotePath, item.name)}" 吗？',
      confirmLabel: '删除',
    );
    if (!ok) return;
    try {
      await widget.controller.deleteRemote(item);
    } catch (e) {
      widget.onError('删除远端项失败: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    final ctrl = widget.controller;
    final canUpload = widget.connected && ctrl.selectedLocal != null && !ctrl.selectedLocal!.isDir;
    final canDownload = widget.connected && ctrl.selectedRemote != null && !ctrl.selectedRemote!.isDir;
    final canVerify = canUpload && canDownload;
    final canRun = widget.connected && ctrl.selectedRemote != null && !ctrl.selectedRemote!.isDir;

    return LayoutBuilder(
      builder: (context, constraints) {
        const centerBarWidth = 52.0;
        final avail = (constraints.maxWidth - centerBarWidth).clamp(200.0, 4000.0);
        final leftW = (avail * _splitRatio).clamp(avail * 0.25, avail * 0.75);

        return Row(
          children: [
            // Left Pane: PC Local with Desktop DropTarget
            SizedBox(
              width: leftW,
              child: DropTarget(
                onDragEntered: (_) => setState(() => _isDraggingDrop = true),
                onDragExited: (_) => setState(() => _isDraggingDrop = false),
                onDragDone: (details) {
                  setState(() => _isDraggingDrop = false);
                  final paths = details.files.map((f) => f.path).where((s) => s.isNotEmpty).toList();
                  if (paths.isNotEmpty) {
                    widget.onUploadDroppedPaths(paths);
                  }
                },
                child: AnimatedContainer(
                  duration: widget.reduceMotion ? Duration.zero : MandaraTokens.smoothDuration,
                  decoration: BoxDecoration(
                    color: t.surfacePanel,
                    borderRadius: BorderRadius.circular(t.radiusPanel),
                    border: Border.all(
                      color: _isDraggingDrop ? t.accentPrimary : t.borderDefault,
                      width: _isDraggingDrop ? 1.6 : 1.0,
                    ),
                    boxShadow: _isDraggingDrop
                        ? [
                            BoxShadow(
                              color: t.accentPrimary.withValues(alpha: 0.22),
                              blurRadius: 16,
                            ),
                          ]
                        : null,
                  ),
                  child: _buildLocalPane(context, t),
                ),
              ),
            ),

            // Center resizable splitter + vertical quick action bar
            MouseRegion(
              cursor: SystemMouseCursors.resizeColumn,
              onEnter: (_) => setState(() => _hoverDivider = true),
              onExit: (_) => setState(() => _hoverDivider = false),
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragUpdate: (d) {
                  setState(() {
                    _splitRatio = ((_splitRatio * avail + d.delta.dx) / avail).clamp(0.26, 0.74);
                  });
                },
                child: SizedBox(
                  width: centerBarWidth,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedContainer(
                        duration: widget.reduceMotion ? Duration.zero : MandaraTokens.smoothDuration,
                        width: 2,
                        height: 28,
                        decoration: BoxDecoration(
                          color: _hoverDivider ? t.accentPrimary : t.borderSubtle,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _QuickActionIcon(
                        icon: Icons.arrow_forward_rounded,
                        tooltip: '上传选中文件（含传完即跑选项）',
                        tone: t.accentPrimary,
                        enabled: canUpload,
                        onTap: () => widget.onUploadFile(ctrl.selectedLocal!),
                      ),
                      const SizedBox(height: 8),
                      _QuickActionIcon(
                        icon: Icons.arrow_back_rounded,
                        tooltip: '下载选中远端文件',
                        tone: t.accentPrimary,
                        enabled: canDownload,
                        onTap: () => widget.onDownloadFile(ctrl.selectedRemote!),
                      ),
                      const SizedBox(height: 8),
                      _QuickActionIcon(
                        icon: Icons.verified_outlined,
                        tooltip: '对比校验（左右各选一个文件）',
                        tone: t.statusSuccess,
                        enabled: canVerify,
                        onTap: widget.onCompareVerify,
                      ),
                      const SizedBox(height: 8),
                      _QuickActionIcon(
                        icon: Icons.play_arrow_rounded,
                        tooltip: '运行选中远端文件',
                        tone: t.accentWarmAction,
                        enabled: canRun,
                        onTap: () => widget.onRunRemote(ctrl.selectedRemote!),
                      ),
                      const SizedBox(height: 10),
                      AnimatedContainer(
                        duration: widget.reduceMotion ? Duration.zero : MandaraTokens.smoothDuration,
                        width: 2,
                        height: 28,
                        decoration: BoxDecoration(
                          color: _hoverDivider ? t.accentPrimary : t.borderSubtle,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Right Pane: RK3588 Remote
            Expanded(
              child: GlassPanel(
                child: _buildRemotePane(context, t),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildLocalPane(BuildContext context, MandaraTokens t) {
    final ctrl = widget.controller;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Pane header
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 6),
          child: Row(
            children: [
              Icon(Icons.computer_rounded, size: 15, color: t.accentPrimary),
              const SizedBox(width: 6),
              Text(
                'PC 本地',
                style: t.ui(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final drv in ctrl.drives) ...[
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: StatusPill(
                            label: drv.replaceAll('\\', ''),
                            foreground: ctrl.localPath.toUpperCase().startsWith(drv.toUpperCase())
                                ? t.textOnAccent
                                : t.textSecondary,
                            background: ctrl.localPath.toUpperCase().startsWith(drv.toUpperCase())
                                ? t.accentPrimary
                                : t.surfaceInput,
                            borderColor: ctrl.localPath.toUpperCase().startsWith(drv.toUpperCase())
                                ? t.accentPrimary
                                : t.borderDefault,
                            onTap: () => ctrl.loadLocal(drv),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.create_new_folder_outlined, size: 16),
                color: t.textSecondary,
                tooltip: '新建本地文件夹',
                onPressed: _newLocalFolder,
                visualDensity: VisualDensity.compact,
              ),
              IconButton(
                icon: const Icon(Icons.drive_file_rename_outline_rounded, size: 15.5),
                color: ctrl.selectedLocal != null ? t.textSecondary : t.textMuted,
                tooltip: '重命名选中项',
                onPressed: ctrl.selectedLocal != null ? () => _renameLocal(ctrl.selectedLocal!) : null,
                visualDensity: VisualDensity.compact,
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline_rounded, size: 16),
                color: ctrl.selectedLocal != null ? t.statusDanger : t.textMuted,
                tooltip: '删除选中文件/文件夹',
                onPressed: ctrl.selectedLocal != null ? () => _deleteLocal(ctrl.selectedLocal!) : null,
                visualDensity: VisualDensity.compact,
              ),
              IconButton(
                icon: const Icon(Icons.arrow_upward_rounded, size: 16),
                color: t.textSecondary,
                tooltip: '上级目录',
                onPressed: ctrl.localGoUp,
                visualDensity: VisualDensity.compact,
              ),
              IconButton(
                icon: const Icon(Icons.refresh_rounded, size: 16),
                color: t.textSecondary,
                tooltip: '刷新本地目录',
                onPressed: ctrl.refreshLocal,
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        ),
        // Address bar
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
          child: SizedBox(
            height: 30,
            child: TextField(
              controller: _localAddrCtrl,
              style: t.mono(fontSize: 11.5),
              decoration: InputDecoration(
                prefixIcon: Icon(Icons.folder_open_rounded, size: 14, color: t.textMuted),
                prefixIconConstraints: const BoxConstraints(minWidth: 30),
                contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              ),
              onSubmitted: (v) => ctrl.loadLocal(v.trim()),
            ),
          ),
        ),
        _buildTableHeader(t, showMode: false),
        Expanded(
          child: _isDraggingDrop
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.cloud_upload_outlined, size: 36, color: t.accentPrimary),
                      const SizedBox(height: 8),
                      Text('松开以立即发起上传至 RK3588',
                          style: t.ui(fontSize: 13, fontWeight: FontWeight.w600, color: t.accentPrimary)),
                    ],
                  ),
                )
              : ctrl.localLoading
                  ? Center(child: CircularProgressIndicator(color: t.accentPrimary, strokeWidth: 2))
                  : ctrl.localError != null
                      ? _ErrorState(text: ctrl.localError!)
                      : ctrl.localItems.isEmpty
                          ? _EmptyState(text: '目录为空 · 可从资源管理器拖入文件/文件夹上传')
                          : LayoutBuilder(
                              builder: (ctx, constraints) {
                                final showTime = constraints.maxWidth >= 332;
                                return ListView.builder(
                                  itemExtent: t.rowHeight,
                                  itemCount: ctrl.localItems.length,
                                  itemBuilder: (ctx, i) {
                                    final item = ctrl.localItems[i];
                                    final selected = ctrl.selectedLocal?.fullPath == item.fullPath;
                                    return _LocalFileRow(
                                      key: ValueKey(item.fullPath),
                                      item: item,
                                      selected: selected,
                                      showTime: showTime,
                                      onTap: () => ctrl.selectLocal(item),
                                      onDoubleTap: () {
                                        if (item.isDir) {
                                          ctrl.loadLocal(item.fullPath);
                                        } else if (widget.connected) {
                                          widget.onUploadFile(item);
                                        }
                                      },
                                      onSecondaryTapDown: (details) =>
                                          _showLocalContextMenu(details.globalPosition, item),
                                    );
                                  },
                                );
                              },
                            ),
        ),
        _PaneFooter(
          text: '${ctrl.localItems.length} 项 · 支持拖入文件/文件夹直接上传',
          selectedText: ctrl.selectedLocal != null
              ? '${ctrl.selectedLocal!.name}${ctrl.selectedLocal!.isDir ? "" : " (${formatBytes(ctrl.selectedLocal!.size)})"}'
              : null,
        ),
      ],
    );
  }

  Widget _buildRemotePane(BuildContext context, MandaraTokens t) {
    final ctrl = widget.controller;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 6),
          child: Row(
            children: [
              Icon(Icons.developer_board_rounded, size: 15, color: t.accentSecondary),
              const SizedBox(width: 6),
              Text(
                '目标开发板',
                style: t.ui(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final bm in ctrl.remoteBookmarks) ...[
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: _BookmarkPill(
                            label: bm,
                            active: ctrl.remotePath == bm,
                            removable: bm != '/',
                            onTap: widget.connected ? () => ctrl.loadRemote(bm) : null,
                            onRemove: () => ctrl.removeRemoteBookmark(bm),
                            onSecondaryTapDown: (d) => _showBookmarkContextMenu(d.globalPosition, bm),
                          ),
                        ),
                      ],
                      Tooltip(
                        message: '添加快捷目录书签',
                        child: InkWell(
                          onTap: _addRemoteBookmark,
                          borderRadius: BorderRadius.circular(t.radiusPill),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: t.surfaceInput,
                              borderRadius: BorderRadius.circular(t.radiusPill),
                              border: Border.all(color: t.borderDefault),
                            ),
                            child: Icon(Icons.add_rounded, size: 13, color: t.textSecondary),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.create_new_folder_outlined, size: 16),
                color: widget.connected ? t.textSecondary : t.textMuted,
                tooltip: '新建远端目录',
                onPressed: widget.connected ? _newRemoteFolder : null,
                visualDensity: VisualDensity.compact,
              ),
              IconButton(
                icon: const Icon(Icons.drive_file_rename_outline_rounded, size: 15.5),
                color: widget.connected && ctrl.selectedRemote != null ? t.textSecondary : t.textMuted,
                tooltip: '重命名选中项',
                onPressed: widget.connected && ctrl.selectedRemote != null
                    ? () => _renameRemote(ctrl.selectedRemote!)
                    : null,
                visualDensity: VisualDensity.compact,
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline_rounded, size: 16),
                color: widget.connected && ctrl.selectedRemote != null ? t.statusDanger : t.textMuted,
                tooltip: '删除选中文件/目录',
                onPressed: widget.connected && ctrl.selectedRemote != null
                    ? () => _deleteRemote(ctrl.selectedRemote!)
                    : null,
                visualDensity: VisualDensity.compact,
              ),
              IconButton(
                icon: const Icon(Icons.arrow_upward_rounded, size: 16),
                color: widget.connected ? t.textSecondary : t.textMuted,
                tooltip: '上级目录',
                onPressed: widget.connected ? ctrl.remoteGoUp : null,
                visualDensity: VisualDensity.compact,
              ),
              IconButton(
                icon: const Icon(Icons.refresh_rounded, size: 16),
                color: widget.connected ? t.textSecondary : t.textMuted,
                tooltip: '刷新远端目录',
                onPressed: widget.connected ? ctrl.refreshRemote : null,
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
          child: SizedBox(
            height: 30,
            child: TextField(
              controller: _remoteAddrCtrl,
              enabled: widget.connected,
              style: t.mono(fontSize: 11.5),
              decoration: InputDecoration(
                prefixIcon: Icon(Icons.terminal_rounded, size: 14, color: t.textMuted),
                prefixIconConstraints: const BoxConstraints(minWidth: 30),
                hintText: '/userdata',
                contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              ),
              onSubmitted: (v) {
                if (v.contains(r'\')) {
                  widget.onError('远端 POSIX 路径请使用 "/" 分隔符，禁止使用反斜杠 "\\"');
                  return;
                }
                ctrl.loadRemote(v.trim());
              },
            ),
          ),
        ),
        _buildTableHeader(t, showMode: true),
        Expanded(
          child: !widget.connected
              ? const _EmptyState(text: '点击顶部「连接」以浏览开发板文件系统')
              : ctrl.remoteLoading
                  ? Center(child: CircularProgressIndicator(color: t.accentPrimary, strokeWidth: 2))
                  : ctrl.remoteError != null
                      ? _ErrorState(text: ctrl.remoteError!)
                      : ctrl.remoteItems.isEmpty
                          ? const _EmptyState(text: '远端目录为空')
                          : LayoutBuilder(
                              builder: (ctx, constraints) {
                                final showTime = constraints.maxWidth >= 452;
                                final showPerm = constraints.maxWidth >= 362;
                                return ListView.builder(
                                  itemExtent: t.rowHeight,
                                  itemCount: ctrl.remoteItems.length,
                                  itemBuilder: (ctx, i) {
                                    final item = ctrl.remoteItems[i];
                                    final selected = ctrl.selectedRemote?.name == item.name;
                                    return _RemoteFileRow(
                                      key: ValueKey(item.name),
                                      item: item,
                                      selected: selected,
                                      showPerm: showPerm,
                                      showTime: showTime,
                                      onTap: () => ctrl.selectRemote(item),
                                      onDoubleTap: () {
                                        if (item.isDir) {
                                          ctrl.loadRemote(posixJoin(ctrl.remotePath, item.name));
                                        } else {
                                          widget.onDownloadFile(item);
                                        }
                                      },
                                      onSecondaryTapDown: (details) =>
                                          _showRemoteContextMenu(details.globalPosition, item),
                                    );
                                  },
                                );
                              },
                            ),
        ),
        _PaneFooter(
          text: widget.connected ? '${ctrl.remoteItems.length} 项 · POSIX 路径规范' : '未连接',
          selectedText: ctrl.selectedRemote != null
              ? '${ctrl.selectedRemote!.name}${ctrl.selectedRemote!.isDir ? "" : " (${formatBytes(ctrl.selectedRemote!.size)})"}'
              : null,
        ),
      ],
    );
  }

  Widget _buildTableHeader(MandaraTokens t, {required bool showMode}) {
    final style = t.ui(
      fontSize: 11,
      fontWeight: FontWeight.w500,
      color: t.textSecondary,
      letterSpacing: 0.4,
    );
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: t.surfaceCard.withValues(alpha: 0.55),
        border: Border(
          top: BorderSide(color: t.borderSubtle),
          bottom: BorderSide(color: t.borderSubtle),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final showTime = constraints.maxWidth >= (showMode ? 430 : 310);
          final showPerm = showMode && constraints.maxWidth >= 340;
          return Row(
            children: [
              Expanded(child: Text('名称', style: style)),
              SizedBox(width: 72, child: Text('大小', style: style, textAlign: TextAlign.right)),
              if (showPerm)
                SizedBox(width: 88, child: Text('权限位', style: style, textAlign: TextAlign.right)),
              if (showTime)
                SizedBox(width: 112, child: Text('修改时间', style: style, textAlign: TextAlign.right)),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showLocalContextMenu(Offset pos, LocalFileItem item) async {
    final ctrl = widget.controller;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(pos.dx, pos.dy, pos.dx, pos.dy),
      items: [
        if (!item.isDir && widget.connected)
          const PopupMenuItem(value: 'upload', child: Text('上传至 RK3588...')),
        if (!item.isDir && widget.connected && ctrl.selectedRemote != null && !ctrl.selectedRemote!.isDir)
          const PopupMenuItem(value: 'verify', child: Text('与右侧选中文件对比校验')),
        const PopupMenuItem(value: 'rename', child: Text('重命名')),
        const PopupMenuItem(value: 'delete', child: Text('删除')),
      ],
    );
    if (choice == 'upload') widget.onUploadFile(item);
    if (choice == 'verify') widget.onCompareVerify();
    if (choice == 'rename') await _renameLocal(item);
    if (choice == 'delete') await _deleteLocal(item);
  }

  Future<void> _showRemoteContextMenu(Offset pos, RemoteFileItem item) async {
    final ctrl = widget.controller;
    final fullRemote = posixJoin(ctrl.remotePath, item.name);
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(pos.dx, pos.dy, pos.dx, pos.dy),
      items: [
        if (!item.isDir)
          const PopupMenuItem(value: 'download', child: Text('下载到本地')),
        if (!item.isDir && ctrl.selectedLocal != null && !ctrl.selectedLocal!.isDir)
          const PopupMenuItem(value: 'verify', child: Text('与左侧选中文件对比校验')),
        if (!item.isDir)
          const PopupMenuItem(value: 'run', child: Text('运行程序...')),
        if (!item.isDir && !item.isExecutable)
          const PopupMenuItem(value: 'chmod', child: Text('赋予可执行权限 (chmod +x)')),
        if (item.isKernelModule)
          const PopupMenuItem(value: 'insmod', child: Text('加载内核模块 (.ko)')),
        if (item.isDir)
          const PopupMenuItem(value: 'bookmark', child: Text('固定为快捷书签')),
        const PopupMenuItem(value: 'rename', child: Text('重命名')),
        const PopupMenuItem(value: 'delete', child: Text('删除')),
      ],
    );
    if (choice == 'download') widget.onDownloadFile(item);
    if (choice == 'verify') widget.onCompareVerify();
    if (choice == 'run') widget.onRunRemote(item);
    if (choice == 'chmod') widget.onChmodExec(item);
    if (choice == 'insmod') widget.onLoadKernelModule(fullRemote);
    if (choice == 'bookmark') ctrl.addRemoteBookmark(fullRemote);
    if (choice == 'rename') await _renameRemote(item);
    if (choice == 'delete') await _deleteRemote(item);
  }
}

/// Recursively expands dropped local file/directory paths into concrete file paths.
Future<List<String>> expandDroppedPaths(List<String> rawPaths) async {
  final files = <String>[];
  for (final raw in rawPaths) {
    final type = await FileSystemEntity.type(raw);
    if (type == FileSystemEntityType.file) {
      files.add(raw);
    } else if (type == FileSystemEntityType.directory) {
      await for (final ent in Directory(raw).list(recursive: true, followLinks: false)) {
        if (ent is File) {
          files.add(ent.path);
        }
      }
    }
  }
  return files;
}

class _LocalFileRow extends StatefulWidget {
  const _LocalFileRow({
    super.key,
    required this.item,
    required this.selected,
    required this.showTime,
    required this.onTap,
    required this.onDoubleTap,
    required this.onSecondaryTapDown,
  });

  final LocalFileItem item;
  final bool selected;
  final bool showTime;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;
  final GestureTapDownCallback onSecondaryTapDown;

  @override
  State<_LocalFileRow> createState() => _LocalFileRowState();
}

class _LocalFileRowState extends State<_LocalFileRow> {
  bool _hover = false;
  DateTime? _lastTapAt;

  // Instant 0ms selection: avoid GestureDetector.onDoubleTap 300ms arena delay.
  void _handleTap() {
    final now = DateTime.now();
    widget.onTap();
    if (_lastTapAt != null &&
        now.difference(_lastTapAt!) <= const Duration(milliseconds: 350)) {
      _lastTapAt = null;
      widget.onDoubleTap();
    } else {
      _lastTapAt = now;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    final item = widget.item;
    final bg = widget.selected
        ? t.surfaceSelected
        : _hover
            ? t.surfaceHover
            : Colors.transparent;

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _handleTap,
        onSecondaryTapDown: widget.onSecondaryTapDown,
        child: Container(
          height: t.rowHeight,
          padding: const EdgeInsets.only(left: 10, right: 12),
          decoration: BoxDecoration(
            color: bg,
            border: Border(
              left: BorderSide(
                color: widget.selected ? t.accentPrimary : Colors.transparent,
                width: 2,
              ),
              bottom: BorderSide(color: t.borderSubtle),
            ),
          ),
          child: Row(
            children: [
              Icon(
                item.isDir ? Icons.folder_rounded : _fileIcon(item.name),
                size: 15,
                color: item.isDir ? t.accentSecondary : t.textSecondary,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        item.name,
                        style: t.ui(
                          fontSize: 12.5,
                          fontWeight: item.isDir ? FontWeight.w500 : FontWeight.w400,
                          color: t.textPrimary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (item.elfArch != null) ...[
                      const SizedBox(width: 6),
                      _ElfPill(arch: item.elfArch!),
                    ],
                  ],
                ),
              ),
              SizedBox(
                width: 72,
                child: Text(
                  item.isDir ? '--' : formatBytes(item.size),
                  style: t.mono(fontSize: 11, color: t.textSecondary),
                  textAlign: TextAlign.right,
                ),
              ),
              if (widget.showTime)
                SizedBox(
                  width: 112,
                  child: Text(
                    formatDateTime(item.mtime),
                    style: t.mono(fontSize: 11, color: t.textMuted),
                    textAlign: TextAlign.right,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RemoteFileRow extends StatefulWidget {
  const _RemoteFileRow({
    super.key,
    required this.item,
    required this.selected,
    required this.showPerm,
    required this.showTime,
    required this.onTap,
    required this.onDoubleTap,
    required this.onSecondaryTapDown,
  });

  final RemoteFileItem item;
  final bool selected;
  final bool showPerm;
  final bool showTime;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;
  final GestureTapDownCallback onSecondaryTapDown;

  @override
  State<_RemoteFileRow> createState() => _RemoteFileRowState();
}

class _RemoteFileRowState extends State<_RemoteFileRow> {
  bool _hover = false;
  DateTime? _lastTapAt;

  // Instant 0ms selection: avoid GestureDetector.onDoubleTap 300ms arena delay.
  void _handleTap() {
    final now = DateTime.now();
    widget.onTap();
    if (_lastTapAt != null &&
        now.difference(_lastTapAt!) <= const Duration(milliseconds: 350)) {
      _lastTapAt = null;
      widget.onDoubleTap();
    } else {
      _lastTapAt = now;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    final item = widget.item;
    final bg = widget.selected
        ? t.surfaceSelected
        : _hover
            ? t.surfaceHover
            : Colors.transparent;

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _handleTap,
        onSecondaryTapDown: widget.onSecondaryTapDown,
        child: Container(
          height: t.rowHeight,
          padding: const EdgeInsets.only(left: 10, right: 12),
          decoration: BoxDecoration(
            color: bg,
            border: Border(
              left: BorderSide(
                color: widget.selected ? t.accentPrimary : Colors.transparent,
                width: 2,
              ),
              bottom: BorderSide(color: t.borderSubtle),
            ),
          ),
          child: Row(
            children: [
              Icon(
                item.isDir ? Icons.folder_rounded : _fileIcon(item.name),
                size: 15,
                color: item.isDir
                    ? t.accentPrimary
                    : item.isKernelModule
                        ? t.accentSecondary
                        : t.textSecondary,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        item.name,
                        style: t.ui(
                          fontSize: 12.5,
                          fontWeight: item.isDir ? FontWeight.w500 : FontWeight.w400,
                          color: t.textPrimary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (item.elfArch != null) ...[
                      const SizedBox(width: 6),
                      _ElfPill(arch: item.elfArch!),
                    ],
                  ],
                ),
              ),
              SizedBox(
                width: 72,
                child: Text(
                  item.isDir ? '--' : formatBytes(item.size),
                  style: t.mono(fontSize: 11, color: t.textSecondary),
                  textAlign: TextAlign.right,
                ),
              ),
              if (widget.showPerm)
                SizedBox(
                  width: 88,
                  child: Text(
                    item.mode,
                    style: t.mono(
                      fontSize: 10.5,
                      color: item.isExecutable ? t.statusSuccess : t.textMuted,
                    ),
                    textAlign: TextAlign.right,
                  ),
                ),
              if (widget.showTime)
                SizedBox(
                  width: 112,
                  child: Text(
                    formatDateTime(item.mtime),
                    style: t.mono(fontSize: 11, color: t.textMuted),
                    textAlign: TextAlign.right,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BookmarkPill extends StatelessWidget {
  const _BookmarkPill({
    required this.label,
    required this.active,
    required this.removable,
    required this.onTap,
    required this.onRemove,
    required this.onSecondaryTapDown,
  });

  final String label;
  final bool active;
  final bool removable;
  final VoidCallback? onTap;
  final VoidCallback onRemove;
  final GestureTapDownCallback onSecondaryTapDown;

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    final fg = active ? t.textOnAccent : t.textSecondary;
    final bg = active ? t.accentPrimary : t.surfaceInput;
    final bd = active ? t.accentPrimary : t.borderDefault;

    final hoverTint = active
        ? t.textOnAccent.withValues(alpha: 0.16)
        : t.surfaceHover;
    final highlightTint = active
        ? t.textOnAccent.withValues(alpha: 0.22)
        : t.surfaceHover.withValues(alpha: 0.7);

    return GestureDetector(
      onSecondaryTapDown: removable ? onSecondaryTapDown : null,
      child: Container(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(t.radiusPill),
          border: Border.all(color: bd),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                onTap: onTap,
                hoverColor: hoverTint,
                highlightColor: highlightTint,
                borderRadius: BorderRadius.horizontal(
                  left: Radius.circular(t.radiusPill),
                  right: Radius.circular(removable ? 4 : t.radiusPill),
                ),
                child: Padding(
                  padding: EdgeInsets.only(
                    left: 7,
                    right: removable ? 3 : 7,
                    top: 2,
                    bottom: 2,
                  ),
                  child: Text(
                    label,
                    style: t.mono(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ),
              ),
              if (removable)
                Tooltip(
                  message: '删除书签 $label',
                  child: InkWell(
                    onTap: onRemove,
                    hoverColor: hoverTint,
                    highlightColor: highlightTint,
                    borderRadius: BorderRadius.horizontal(
                      right: Radius.circular(t.radiusPill),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 1, right: 5, top: 3, bottom: 3),
                      child: Icon(
                        Icons.close_rounded,
                        size: 11,
                        color: active ? t.textOnAccent.withValues(alpha: 0.85) : t.textMuted,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ElfPill extends StatelessWidget {
  const _ElfPill({required this.arch});

  final String arch;

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    final compat = ElfInspector.compatForArchLabel(arch);
    final label = switch (arch) {
      'aarch64' => 'ARM64',
      _ => arch,
    };
    final fg = switch (compat) {
      ElfCompat.ok => t.statusSuccess,
      ElfCompat.mismatch => t.statusDanger,
      _ => t.statusWarning,
    };
    return StatusPill(
      label: label,
      foreground: fg,
      fontSize: 9.5,
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
    );
  }
}

class _QuickActionIcon extends StatelessWidget {
  const _QuickActionIcon({
    required this.icon,
    required this.tooltip,
    required this.tone,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final Color tone;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: enabled ? tone.withValues(alpha: 0.14) : t.surfaceCard.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: enabled ? tone.withValues(alpha: 0.45) : t.borderSubtle,
              ),
            ),
            child: Icon(icon, size: 17, color: enabled ? tone : t.textMuted),
          ),
        ),
      ),
    );
  }
}

class _PaneFooter extends StatelessWidget {
  const _PaneFooter({required this.text, this.selectedText});

  final String text;
  final String? selectedText;

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    return Container(
      height: 25,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: t.surfaceCard.withValues(alpha: 0.45),
        border: Border(top: BorderSide(color: t.borderSubtle)),
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(t.radiusPanel),
          bottomRight: Radius.circular(t.radiusPanel),
        ),
      ),
      child: Row(
        children: [
          Text(text, style: t.ui(fontSize: 10.5, color: t.textMuted)),
          const Spacer(),
          if (selectedText != null)
            Flexible(
              child: Text(
                selectedText!,
                style: t.mono(fontSize: 10.5, color: t.textSecondary),
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    return Center(
      child: Text(text, style: t.ui(fontSize: 12.5, color: t.textMuted)),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          text,
          style: t.mono(fontSize: 12, color: t.statusDanger),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}

IconData _fileIcon(String name) {
  final ext = p.extension(name).toLowerCase();
  return switch (ext) {
    '.ko' => Icons.extension_rounded,
    '.elf' || '.out' || '.so' => Icons.memory_rounded,
    '.sh' => Icons.terminal_rounded,
    '.c' || '.h' || '.cpp' || '.go' || '.py' || '.dart' => Icons.code_rounded,
    '.txt' || '.md' || '.log' => Icons.description_outlined,
    '.zip' || '.tar' || '.gz' || '.xz' => Icons.archive_outlined,
    _ => Icons.insert_drive_file_outlined,
  };
}
