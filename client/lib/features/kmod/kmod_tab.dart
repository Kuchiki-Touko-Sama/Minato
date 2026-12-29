import 'package:material_ui/material_ui.dart';

import '../../core/protocol/models.dart';
import '../../core/theme/mandara_theme.dart';
import '../../shared/formatters.dart';
import '../../shared/mandara_widgets.dart';
import 'kmod_controller.dart';

class KmodTab extends StatefulWidget {
  const KmodTab({
    super.key,
    required this.controller,
    required this.connected,
    required this.onNotice,
  });

  final KmodController controller;
  final bool connected;
  final ValueChanged<String> onNotice;

  @override
  State<KmodTab> createState() => _KmodTabState();
}

class _KmodTabState extends State<KmodTab> {
  late final TextEditingController _koPathCtrl;
  late final TextEditingController _paramsCtrl;
  final FocusNode _koPathFocus = FocusNode();
  final ScrollController _dmesgScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _koPathCtrl = TextEditingController(text: widget.controller.pendingKoPath);
    _paramsCtrl = TextEditingController(text: widget.controller.params);
    widget.controller.addListener(_syncPath);
  }

  void _syncPath() {
    if (widget.controller.pendingKoPath.isNotEmpty &&
        widget.controller.pendingKoPath != _koPathCtrl.text &&
        !_koPathFocus.hasFocus) {
      _koPathCtrl.text = widget.controller.pendingKoPath;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_dmesgScroll.hasClients && widget.controller.dmesgLines.isNotEmpty) {
        _dmesgScroll.jumpTo(_dmesgScroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _load() async {
    final path = _koPathCtrl.text.trim();
    if (path.isEmpty) return;
    try {
      final res = await widget.controller.loadModule(path, _paramsCtrl.text.trim());
      if (res.ok) {
        widget.onNotice(res.output.isNotEmpty ? res.output : '模块已加载: $path');
      } else {
        widget.onNotice('加载失败：${res.errorMsg.isNotEmpty ? res.errorMsg : res.output}');
      }
    } catch (e) {
      final msg = e is AgentException ? e.message : '$e';
      widget.onNotice('加载失败：$msg');
    }
  }

  Future<void> _unload(ModuleInfo mod) async {
    final refWarn = mod.refCount > 0
        ? '\n\n⚠️ 当前引用计数为 ${mod.refCount}（被 ${mod.usedBy} 依赖），卸载可能会失败。'
        : '';
    final ok = await showConfirmDialog(
      context,
      title: '确认卸载内核模块 ${mod.name}',
      message: '将执行 rmmod ${mod.name} 并自动附带最新 dmesg 输出。$refWarn',
      confirmLabel: '卸载',
      tone: MandaraButtonTone.amber,
    );
    if (!ok) return;
    try {
      final res = await widget.controller.unloadModule(mod.name);
      if (res.ok) {
        widget.onNotice(res.output.isNotEmpty ? res.output : '已卸载模块 ${mod.name}');
      } else {
        widget.onNotice('卸载失败：${res.errorMsg.isNotEmpty ? res.errorMsg : res.output}');
      }
    } catch (e) {
      final msg = e is AgentException ? e.message : '$e';
      widget.onNotice('卸载失败：$msg');
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncPath);
    _koPathFocus.dispose();
    _koPathCtrl.dispose();
    _paramsCtrl.dispose();
    _dmesgScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    final ctrl = widget.controller;
    final mods = ctrl.filteredModules;
    final dmesg = ctrl.dmesgLines;
    final hiStart = (dmesg.length - ctrl.highlightedTailCount).clamp(0, dmesg.length);

    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // insmod bar
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                SizedBox(
                  width: 250,
                  height: 30,
                  child: TextField(
                    controller: _koPathCtrl,
                    focusNode: _koPathFocus,
                    style: t.mono(fontSize: 11.5),
                    decoration: const InputDecoration(hintText: '远端 .ko 路径（右键文件可一键填入）'),
                    onChanged: ctrl.setPendingKoPath,
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 170,
                  height: 30,
                  child: TextField(
                    controller: _paramsCtrl,
                    style: t.mono(fontSize: 11.5),
                    decoration: const InputDecoration(hintText: 'insmod 参数（如 debug=1）'),
                    onChanged: ctrl.setParams,
                  ),
                ),
                const SizedBox(width: 6),
                MandaraButton(
                  label: '加载模块',
                  icon: Icons.extension_rounded,
                  tone: MandaraButtonTone.primary,
                  filled: true,
                  compact: true,
                  onPressed: widget.connected && _koPathCtrl.text.trim().isNotEmpty ? _load : null,
                ),
                const SizedBox(width: 6),
                MandaraButton(
                  label: '查看最新 dmesg',
                  icon: Icons.article_outlined,
                  compact: true,
                  onPressed: widget.connected ? ctrl.fetchDmesg : null,
                ),
                const SizedBox(width: 6),
                for (final n in [20, 30, 50, 100]) ...[
                  StatusPill(
                    label: '$n',
                    foreground: ctrl.dmesgRequestLines == n ? t.textOnAccent : t.textMuted,
                    background: ctrl.dmesgRequestLines == n ? t.accentSecondary : t.surfaceInput,
                    borderColor: ctrl.dmesgRequestLines == n ? t.accentSecondary : t.borderSubtle,
                    fontSize: 9.5,
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    onTap: () => ctrl.setDmesgRequestLines(n),
                    tooltip: 'dmesg 末尾行数: $n',
                  ),
                  const SizedBox(width: 3),
                ],
                const SizedBox(width: 4),
                IconButton(
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  tooltip: '刷新已加载模块列表',
                  color: widget.connected ? t.textSecondary : t.textMuted,
                  onPressed: widget.connected ? ctrl.refresh : null,
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Upper: loaded modules table + Lower: dmesg log
          Expanded(
            flex: 5,
            child: !widget.connected
                ? Center(child: Text('未连接开发板', style: t.ui(fontSize: 12, color: t.textMuted)))
                : ctrl.error != null
                    ? Center(child: Text(ctrl.error!, style: t.mono(fontSize: 11.5, color: t.statusDanger)))
                    : Column(
                        children: [
                          Container(
                            height: 24,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: t.surfaceCard.withValues(alpha: 0.55),
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
                              border: Border.all(color: t.borderSubtle),
                            ),
                            child: Row(
                              children: [
                                Expanded(flex: 3, child: Text('模块名', style: t.ui(fontSize: 11, color: t.textSecondary))),
                                SizedBox(width: 90, child: Text('大小', style: t.ui(fontSize: 11, color: t.textSecondary), textAlign: TextAlign.right)),
                                SizedBox(width: 72, child: Text('引用计数', style: t.ui(fontSize: 11, color: t.textSecondary), textAlign: TextAlign.right)),
                                Expanded(flex: 3, child: Padding(padding: const EdgeInsets.only(left: 14), child: Text('依赖模块', style: t.ui(fontSize: 11, color: t.textSecondary)))),
                                SizedBox(width: 76, child: Text('状态', style: t.ui(fontSize: 11, color: t.textSecondary))),
                                SizedBox(width: 70, child: Text('操作', style: t.ui(fontSize: 11, color: t.textSecondary), textAlign: TextAlign.right)),
                              ],
                            ),
                          ),
                          Expanded(
                            child: Container(
                              decoration: BoxDecoration(
                                color: t.surfaceInput.withValues(alpha: 0.65),
                                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(8)),
                                border: Border(
                                  left: BorderSide(color: t.borderSubtle),
                                  right: BorderSide(color: t.borderSubtle),
                                  bottom: BorderSide(color: t.borderSubtle),
                                ),
                              ),
                              child: mods.isEmpty
                                  ? Center(child: Text('无已加载模块', style: t.ui(fontSize: 11.5, color: t.textMuted)))
                                  : ListView.builder(
                                      itemExtent: 30,
                                      itemCount: mods.length,
                                      itemBuilder: (ctx, i) {
                                        final m = mods[i];
                                        return Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10),
                                          decoration: BoxDecoration(
                                            border: Border(bottom: BorderSide(color: t.borderSubtle)),
                                          ),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                flex: 3,
                                                child: Text(m.name, style: t.mono(fontSize: 11.5, fontWeight: FontWeight.w600)),
                                              ),
                                              SizedBox(
                                                width: 90,
                                                child: Text(formatBytes(m.size),
                                                    style: t.mono(fontSize: 11, color: t.textSecondary),
                                                    textAlign: TextAlign.right),
                                              ),
                                              SizedBox(
                                                width: 72,
                                                child: Text('${m.refCount}',
                                                    style: t.mono(
                                                      fontSize: 11,
                                                      color: m.refCount > 0 ? t.accentSecondary : t.textSecondary,
                                                    ),
                                                    textAlign: TextAlign.right),
                                              ),
                                              Expanded(
                                                flex: 3,
                                                child: Padding(
                                                  padding: const EdgeInsets.only(left: 14),
                                                  child: Text(m.usedBy,
                                                      style: t.mono(fontSize: 11, color: t.textMuted),
                                                      overflow: TextOverflow.ellipsis),
                                                ),
                                              ),
                                              SizedBox(
                                                width: 76,
                                                child: StatusPill(
                                                  label: m.state,
                                                  foreground: t.statusSuccess,
                                                  fontSize: 9.5,
                                                ),
                                              ),
                                              SizedBox(
                                                width: 70,
                                                child: Align(
                                                  alignment: Alignment.centerRight,
                                                  child: MandaraButton(
                                                    label: '卸载',
                                                    tone: MandaraButtonTone.amber,
                                                    pill: true,
                                                    compact: true,
                                                    onPressed: () => _unload(m),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                            ),
                          ),
                        ],
                      ),
          ),
          const SizedBox(height: 6),

          // Lower: dmesg tail viewer with highlighted newly appended lines
          Expanded(
            flex: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: t.surfaceInput,
                borderRadius: BorderRadius.circular(t.radiusCard),
                border: Border.all(color: t.borderSubtle),
              ),
              child: dmesg.isEmpty
                  ? Center(
                      child: Text('dmesg 末尾输出区 · 执行加载/卸载或点击「查看最新 dmesg」后显示',
                          style: t.mono(fontSize: 11, color: t.textMuted)),
                    )
                  : ListView.builder(
                      controller: _dmesgScroll,
                      itemCount: dmesg.length,
                      itemBuilder: (ctx, i) {
                        final isNew = ctrl.highlightedTailCount > 0 && i >= hiStart;
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: isNew ? t.accentPrimarySoft : Colors.transparent,
                            border: Border(
                              left: BorderSide(
                                color: isNew ? t.accentPrimary : Colors.transparent,
                                width: 2,
                              ),
                            ),
                          ),
                          child: SelectableText(
                            dmesg[i],
                            style: t.mono(
                              fontSize: 11.5,
                              height: 1.4,
                              color: isNew ? t.textPrimary : t.terminalStdout,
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
