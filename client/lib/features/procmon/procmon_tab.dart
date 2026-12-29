import 'package:material_ui/material_ui.dart';

import '../../core/protocol/models.dart';
import '../../core/theme/mandara_theme.dart';
import '../../shared/mandara_widgets.dart';
import 'procmon_controller.dart';

class ProcmonTab extends StatelessWidget {
  const ProcmonTab({
    super.key,
    required this.controller,
    required this.connected,
    required this.onNotice,
  });

  final ProcmonController controller;
  final bool connected;
  final ValueChanged<String> onNotice;

  Future<void> _confirmAndKill(BuildContext context, ProcInfo proc, {required bool force}) async {
    final action = force ? '强杀 (SIGKILL)' : '结束 (SIGTERM)';
    final title = proc.criticalWarning
        ? '高危确认：$action 关键系统服务 ${proc.name}'
        : '确认$action 进程 ${proc.name}';
    final msg = proc.criticalWarning
        ? '进程 "${proc.name}" (PID ${proc.pid}) 属于关键系统服务，强行终止可能导致 SSH/远程连接或桌面中断！确定继续吗？'
        : '确定向 PID ${proc.pid} (${proc.name}) 发送 ${force ? "SIGKILL" : "SIGTERM"} 吗？';
    final ok = await showConfirmDialog(
      context,
      title: title,
      message: msg,
      confirmLabel: action,
      tone: force || proc.criticalWarning ? MandaraButtonTone.danger : MandaraButtonTone.amber,
    );
    if (!ok) return;
    try {
      await controller.kill(proc.pid, force: force);
      onNotice('已对 PID ${proc.pid} (${proc.name}) 执行 $action');
    } catch (e) {
      final err = e is AgentException ? e.message : '$e';
      onNotice('操作失败：$err');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    final list = controller.filtered;

    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                SizedBox(
                  width: 220,
                  height: 28,
                  child: TextField(
                    style: t.mono(fontSize: 11.5),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded, size: 14),
                      prefixIconConstraints: BoxConstraints(minWidth: 28),
                      hintText: '搜索 PID / 进程名 / 端口',
                      contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    ),
                    onChanged: controller.setSearch,
                  ),
                ),
                const SizedBox(width: 8),
                for (final (mode, label) in [
                  (ProcFilterMode.all, '全部'),
                  (ProcFilterMode.onlyPorts, '仅端口占用'),
                  (ProcFilterMode.workdir, '工作区相关'),
                ]) ...[
                  StatusPill(
                    label: label,
                    mono: false,
                    foreground: controller.filterMode == mode ? t.textOnAccent : t.textSecondary,
                    background: controller.filterMode == mode ? t.accentPrimary : t.surfaceInput,
                    borderColor: controller.filterMode == mode ? t.accentPrimary : t.borderDefault,
                    onTap: () => controller.setFilterMode(mode),
                  ),
                  const SizedBox(width: 6),
                ],
                const SizedBox(width: 12),
                MandaraButton(
                  label: '刷新',
                  icon: Icons.refresh_rounded,
                  compact: true,
                  onPressed: connected && !controller.loading ? controller.refresh : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Container(
            height: 26,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: t.surfaceCard.withValues(alpha: 0.55),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
              border: Border.all(color: t.borderSubtle),
            ),
            child: Row(
              children: [
                SizedBox(width: 68, child: Text('PID', style: t.ui(fontSize: 11, color: t.textSecondary))),
                SizedBox(width: 140, child: Text('进程名', style: t.ui(fontSize: 11, color: t.textSecondary))),
                Expanded(child: Text('命令行摘要', style: t.ui(fontSize: 11, color: t.textSecondary))),
                SizedBox(width: 170, child: Text('监听端口', style: t.ui(fontSize: 11, color: t.textSecondary))),
                SizedBox(width: 138, child: Text('操作', style: t.ui(fontSize: 11, color: t.textSecondary), textAlign: TextAlign.right)),
              ],
            ),
          ),
          Expanded(
            child: !connected
                ? Center(child: Text('未连接开发板', style: t.ui(fontSize: 12, color: t.textMuted)))
                : controller.loading
                    ? Center(child: CircularProgressIndicator(color: t.accentPrimary, strokeWidth: 2))
                    : controller.error != null
                        ? Center(child: Text(controller.error!, style: t.mono(fontSize: 11.5, color: t.statusDanger)))
                        : list.isEmpty
                            ? Center(child: Text('没有匹配的进程记录', style: t.ui(fontSize: 12, color: t.textMuted)))
                            : Container(
                                decoration: BoxDecoration(
                                  color: t.surfaceInput.withValues(alpha: 0.7),
                                  borderRadius: const BorderRadius.vertical(bottom: Radius.circular(8)),
                                  border: Border(
                                    left: BorderSide(color: t.borderSubtle),
                                    right: BorderSide(color: t.borderSubtle),
                                    bottom: BorderSide(color: t.borderSubtle),
                                  ),
                                ),
                                child: ListView.builder(
                                  itemExtent: 34,
                                  itemCount: list.length,
                                  itemBuilder: (ctx, i) {
                                    final proc = list[i];
                                    return Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10),
                                      decoration: BoxDecoration(
                                        border: Border(bottom: BorderSide(color: t.borderSubtle)),
                                      ),
                                      child: Row(
                                        children: [
                                          SizedBox(
                                            width: 68,
                                            child: Text(
                                              '${proc.pid}',
                                              style: t.mono(
                                                fontSize: 11.5,
                                                color: proc.protected ? t.textMuted : t.textPrimary,
                                              ),
                                            ),
                                          ),
                                          SizedBox(
                                            width: 140,
                                            child: Row(
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    proc.name,
                                                    style: t.ui(
                                                      fontSize: 12,
                                                      fontWeight: FontWeight.w500,
                                                      color: proc.protected ? t.textMuted : t.textPrimary,
                                                    ),
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                if (proc.isManaged) ...[
                                                  const SizedBox(width: 4),
                                                  StatusPill(label: '托管', mono: false, foreground: t.accentPrimary, fontSize: 9.5),
                                                ],
                                              ],
                                            ),
                                          ),
                                          Expanded(
                                            child: Text(
                                              proc.cmd,
                                              style: t.mono(fontSize: 11, color: t.textSecondary),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          SizedBox(
                                            width: 170,
                                            child: SingleChildScrollView(
                                              scrollDirection: Axis.horizontal,
                                              child: Row(
                                                children: [
                                                  for (final pb in proc.ports) ...[
                                                    StatusPill(
                                                      label: '${pb.proto} :${pb.port}',
                                                      foreground: pb.proto.startsWith('TCP')
                                                          ? t.accentPrimary
                                                          : t.accentSecondary,
                                                      fontSize: 10,
                                                    ),
                                                    const SizedBox(width: 4),
                                                  ],
                                                ],
                                              ),
                                            ),
                                          ),
                                          SizedBox(
                                            width: 138,
                                            child: Row(
                                              mainAxisAlignment: MainAxisAlignment.end,
                                              children: proc.protected
                                                  ? [
                                                      Tooltip(
                                                        message: '受保护进程（PID 1 / rk-xferd 自身），板端硬编码拦截终止',
                                                        child: Row(
                                                          mainAxisSize: MainAxisSize.min,
                                                          children: [
                                                            Icon(Icons.lock_outline_rounded, size: 13, color: t.textMuted),
                                                            const SizedBox(width: 4),
                                                            Text('受保护', style: t.ui(fontSize: 11, color: t.textMuted)),
                                                          ],
                                                        ),
                                                      ),
                                                    ]
                                                  : [
                                                      MandaraButton(
                                                        label: '结束',
                                                        tone: MandaraButtonTone.amber,
                                                        pill: true,
                                                        compact: true,
                                                        onPressed: () => _confirmAndKill(context, proc, force: false),
                                                      ),
                                                      const SizedBox(width: 5),
                                                      MandaraButton(
                                                        label: '强杀',
                                                        tone: MandaraButtonTone.danger,
                                                        pill: true,
                                                        compact: true,
                                                        onPressed: () => _confirmAndKill(context, proc, force: true),
                                                      ),
                                                    ],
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
    );
  }
}
