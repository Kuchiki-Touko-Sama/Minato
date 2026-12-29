import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/protocol/models.dart';
import '../../core/theme/mandara_theme.dart';
import '../../shared/formatters.dart';
import '../../shared/mandara_widgets.dart';
import 'runner_controller.dart';

class RunOutputTab extends StatefulWidget {
  const RunOutputTab({
    super.key,
    required this.controller,
    required this.connected,
    required this.onRunRequest,
    required this.onNotice,
  });

  final RunnerController controller;
  final bool connected;
  final Future<void> Function(String path, String args) onRunRequest;
  final ValueChanged<String> onNotice;

  @override
  State<RunOutputTab> createState() => _RunOutputTabState();
}

class _RunOutputTabState extends State<RunOutputTab> {
  final ScrollController _scrollCtrl = ScrollController();
  late final TextEditingController _pathCtrl;
  late final TextEditingController _argsCtrl;
  final FocusNode _pathFocus = FocusNode();
  final TextEditingController _filterCtrl = TextEditingController();
  int _lastLineCount = 0;

  @override
  void initState() {
    super.initState();
    _pathCtrl = TextEditingController(text: widget.controller.targetPath);
    _argsCtrl = TextEditingController(text: widget.controller.argsText);
    widget.controller.addListener(_onChanged);
  }

  void _onChanged() {
    if (widget.controller.targetPath.isNotEmpty &&
        widget.controller.targetPath != _pathCtrl.text &&
        !_pathFocus.hasFocus) {
      _pathCtrl.text = widget.controller.targetPath;
    }
    final count = widget.controller.lines.length;
    if (widget.controller.autoScroll && count != _lastLineCount) {
      _lastLineCount = count;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollCtrl.hasClients) {
          _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
        }
      });
    }
  }

  Future<void> _export() async {
    final loc = await getSaveLocation(
      suggestedName: 'rk3588_run_output.log',
      acceptedTypeGroups: const [
        XTypeGroup(label: '日志文本', extensions: ['log', 'txt']),
      ],
    );
    if (loc == null) return;
    try {
      await widget.controller.exportLogs(loc.path);
      widget.onNotice('日志已导出至 ${loc.path}');
    } catch (e) {
      widget.onNotice('导出失败: $e');
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    _scrollCtrl.dispose();
    _pathFocus.dispose();
    _pathCtrl.dispose();
    _argsCtrl.dispose();
    _filterCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    final ctrl = widget.controller;
    final items = ctrl.filteredLines;

    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top toolbar
          Row(
            children: [
              Expanded(
                flex: 3,
                child: SizedBox(
                  height: 30,
                  child: TextField(
                    controller: _pathCtrl,
                    focusNode: _pathFocus,
                    style: t.mono(fontSize: 11.5),
                    decoration: const InputDecoration(hintText: '远端程序路径，如 /userdata/demo_arm64'),
                    onChanged: ctrl.setTargetPath,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 2,
                child: SizedBox(
                  height: 30,
                  child: TextField(
                    controller: _argsCtrl,
                    style: t.mono(fontSize: 11.5),
                    decoration: const InputDecoration(hintText: '参数（可选）'),
                    onChanged: ctrl.setArgsText,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              MandaraButton(
                label: '运行',
                icon: Icons.play_arrow_rounded,
                tone: MandaraButtonTone.primary,
                filled: true,
                pill: true,
                compact: true,
                onPressed: widget.connected && !ctrl.running && _pathCtrl.text.trim().isNotEmpty
                    ? () => widget.onRunRequest(_pathCtrl.text.trim(), _argsCtrl.text.trim())
                    : null,
              ),
              const SizedBox(width: 6),
              MandaraButton(
                label: '停止 TERM',
                icon: Icons.stop_rounded,
                tone: MandaraButtonTone.amber,
                pill: true,
                compact: true,
                onPressed: ctrl.running
                    ? () => ctrl.stop(force: false).catchError((Object e) {
                          widget.onNotice('停止失败: $e');
                          return false;
                        })
                    : null,
              ),
              const SizedBox(width: 6),
              MandaraButton(
                label: '强杀 KILL',
                icon: Icons.dangerous_outlined,
                tone: MandaraButtonTone.danger,
                pill: true,
                compact: true,
                onPressed: ctrl.running
                    ? () => ctrl.stop(force: true).catchError((Object e) {
                          widget.onNotice('强杀失败: $e');
                          return false;
                        })
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 6),
          // Second compact status/filter row
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if (ctrl.running)
                  StatusPill(
                    label: 'RUNNING · PID ${ctrl.pid ?? "-"}',
                    leadingDotColor: t.statusSuccess,
                    foreground: t.statusSuccess,
                  )
                else if (ctrl.exitCode != null)
                  StatusPill(
                    label: 'EXIT ${ctrl.exitCode}${ctrl.lastElapsedMs != null ? " · ${ctrl.lastElapsedMs}ms" : ""}',
                    foreground: ctrl.exitCode == 0 ? t.statusSuccess : t.statusDanger,
                  )
                else
                  StatusPill(label: 'IDLE', foreground: t.textMuted),
                const SizedBox(width: 8),
                SizedBox(
                  width: 170,
                  height: 26,
                  child: TextField(
                    controller: _filterCtrl,
                    style: t.mono(fontSize: 11),
                    decoration: const InputDecoration(
                      hintText: '过滤关键字...',
                      contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    ),
                    onChanged: ctrl.setFilter,
                  ),
                ),
                const SizedBox(width: 8),
                StatusPill(
                  label: '自动滚屏',
                  foreground: ctrl.autoScroll ? t.accentPrimary : t.textMuted,
                  onTap: () => ctrl.setAutoScroll(!ctrl.autoScroll),
                ),
                const SizedBox(width: 6),
                StatusPill(
                  label: ctrl.keepAlive ? '断线保留: 开' : '断线回收: 开',
                  foreground: ctrl.keepAlive ? t.accentSecondary : t.textSecondary,
                  tooltip: '切换断开控制通道时是否保留托管实验进程',
                  onTap: () => ctrl.setKeepAlive(!ctrl.keepAlive),
                ),
                const SizedBox(width: 12),
                Text('${ctrl.lines.length}/5000 行',
                    style: t.mono(fontSize: 10.5, color: t.textMuted)),
                const SizedBox(width: 6),
                MandaraButton(
                  label: '清空',
                  icon: Icons.delete_sweep_outlined,
                  compact: true,
                  onPressed: ctrl.lines.isNotEmpty ? ctrl.clearOutput : null,
                ),
                const SizedBox(width: 6),
                MandaraButton(
                  label: '导出',
                  icon: Icons.download_outlined,
                  compact: true,
                  onPressed: ctrl.lines.isNotEmpty ? _export : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          // Dark terminal output area (#0A1520)
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: t.surfaceInput,
                borderRadius: BorderRadius.circular(t.radiusCard),
                border: Border.all(color: t.borderSubtle),
              ),
              child: items.isEmpty
                  ? Center(
                      child: Text(
                        '等待运行输出 · 支持右键远端 ELF 程序或上传时勾选「传完即跑」',
                        style: t.mono(fontSize: 11.5, color: t.textMuted),
                      ),
                    )
                  : ListView.builder(
                      controller: _scrollCtrl,
                      itemCount: items.length,
                      itemBuilder: (ctx, i) {
                        final line = items[i];
                        final color = switch (line.stream) {
                          OutputStreamKind.stdout => t.terminalStdout,
                          OutputStreamKind.stderr => t.terminalStderr,
                          OutputStreamKind.system => t.accentPrimary,
                        };
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 1),
                          child: SelectableText.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '${formatClock(line.timestamp)} ',
                                  style: t.mono(fontSize: 11, color: t.textMuted, height: 1.45),
                                ),
                                TextSpan(
                                  text: line.text,
                                  style: t.mono(fontSize: 12, color: color, height: 1.45),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
