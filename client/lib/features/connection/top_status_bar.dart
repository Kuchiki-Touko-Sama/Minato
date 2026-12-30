import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../core/network/board_discovery.dart';
import '../../core/network/control_client.dart';
import '../../core/platform/window_controls.dart';
import '../../core/protocol/models.dart';
import '../../core/theme/mandara_theme.dart';
import '../../shared/mandara_widgets.dart';
import 'about_dialog.dart';

/// Compact integrated glass bar (FR-01 connection + FR-07 telemetry dashboard).
class TopStatusBar extends StatelessWidget {
  const TopStatusBar({
    super.key,
    required this.hostCtrl,
    required this.ctrlPortCtrl,
    required this.dataPortCtrl,
    required this.tokenCtrl,
    required this.linkState,
    required this.handshake,
    required this.rttMs,
    required this.telemetry,
    required this.autoReconnect,
    required this.isDarkMode,
    required this.reduceMotion,
    required this.discoveredBoards,
    required this.scanningBoards,
    required this.onConnectToggle,
    required this.onOpenDiscovery,
    required this.onQuickConnectBoard,
    required this.onRefreshTelemetry,
    required this.onToggleAutoReconnect,
    required this.onToggleTheme,
    required this.onToggleReduceMotion,
    required this.onCopyToast,
  });

  final TextEditingController hostCtrl;
  final TextEditingController ctrlPortCtrl;
  final TextEditingController dataPortCtrl;
  final TextEditingController tokenCtrl;
  final LinkState linkState;
  final HandshakeInfo? handshake;
  final int? rttMs;
  final TelemetrySnapshot? telemetry;
  final bool autoReconnect;
  final bool isDarkMode;
  final bool reduceMotion;
  final List<DiscoveredBoard> discoveredBoards;
  final bool scanningBoards;
  final VoidCallback onConnectToggle;
  final VoidCallback onOpenDiscovery;
  final ValueChanged<DiscoveredBoard> onQuickConnectBoard;
  final VoidCallback onRefreshTelemetry;
  final ValueChanged<bool> onToggleAutoReconnect;
  final VoidCallback onToggleTheme;
  final VoidCallback onToggleReduceMotion;
  final ValueChanged<String> onCopyToast;

  void _showAdvancedConnDialog(BuildContext context) {
    bool localAuto = autoReconnect;
    bool localReduce = reduceMotion;
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final t = ctx.mandara;
          return MandaraDialogShell(
            maxWidth: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const AppBrandLogo(size: 32),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('连接与偏好设置',
                            style: t.ui(fontSize: 14, fontWeight: FontWeight.w700)),
                        Text('Minato · 控制 :9000 / 数据 :9001',
                            style: t.mono(fontSize: 11, color: t.textMuted)),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _LabeledField(
                        label: '控制端口',
                        controller: ctrlPortCtrl,
                        hint: '9000',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _LabeledField(
                        label: '数据端口',
                        controller: dataPortCtrl,
                        hint: '9001',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _LabeledField(
                  label: '连接口令 Token（可选）',
                  controller: tokenCtrl,
                  hint: '留空表示无口令校验',
                  obscure: true,
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('断线后自动重连（每 3 秒）', style: t.ui(fontSize: 12.5)),
                  value: localAuto,
                  onChanged: (v) {
                    setState(() => localAuto = v);
                    onToggleAutoReconnect(v);
                  },
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('减少动态效果（跳过弹性与过渡）', style: t.ui(fontSize: 12.5)),
                  value: localReduce,
                  onChanged: (v) {
                    setState(() => localReduce = v);
                    onToggleReduceMotion();
                  },
                ),
                if (handshake != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: t.surfaceInput,
                      borderRadius: BorderRadius.circular(t.radiusInput),
                      border: Border.all(color: t.borderSubtle),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('已连接板端信息',
                            style: t.ui(fontSize: 11, fontWeight: FontWeight.w600, color: t.textSecondary)),
                        const SizedBox(height: 4),
                        Text(
                          '${handshake!.hostname} · ${handshake!.arch} · Linux ${handshake!.kernel}\n'
                          'Agent v${handshake!.agentVer} (proto ${handshake!.protoVer}) · root=${handshake!.root}',
                          style: t.mono(fontSize: 11, color: t.textPrimary, height: 1.45),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    MandaraButton(
                      label: '完成',
                      tone: MandaraButtonTone.primary,
                      filled: true,
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    final connected = linkState == LinkState.connected;
    final connecting = linkState == LinkState.connecting;
    final isSim = handshake?.sim == true || telemetry?.sim == true;

    final statusColor = connected
        ? t.accentPrimary
        : connecting
            ? t.textSecondary
            : t.textMuted;

    final primaryNic = telemetry?.nics.isNotEmpty == true
        ? telemetry!.nics.first
        : null;
    final ipChip = telemetry?.ips.isNotEmpty == true
        ? telemetry!.ips.first
        : null;
    final disks = telemetry?.disks ?? const <DiskInfo>[];

    return GlassPanel(
      borderRadius: t.radiusPanel,
      backgroundColor: t.surfaceGlassBar,
      padding: EdgeInsets.zero,
      child: SizedBox(
        height: 48,
        child: Stack(
          children: [
            // Full-bar background drag surface: any blank pixel drags instantly.
            const Positioned.fill(child: WindowDragArea()),
            Padding(
              padding: const EdgeInsets.only(left: 10, right: 4, top: 4, bottom: 4),
              child: Row(
                children: [
                  // Logo opens About Minato dialog; adjacent brand text stays draggable.
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Tooltip(
                        message: '关于 Minato',
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => showMinatoAboutDialog(
                              context,
                              onNotice: onCopyToast,
                            ),
                            child: const AppBrandLogo(size: 26),
                          ),
                        ),
                      ),
                      WindowDragArea(
                        child: Padding(
                          padding: const EdgeInsets.only(left: 8, right: 12),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Minato',
                                style: t.display(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.2,
                                ),
                              ),
                              Text(
                                'RK3588 工作台',
                                style: t.ui(fontSize: 9.5, color: t.textMuted),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),

            // Connection controls (left zone)
            SizedBox(
              width: 136,
              height: 29,
              child: TextField(
                controller: hostCtrl,
                style: t.mono(fontSize: 11.5),
                decoration: InputDecoration(
                  hintText: '192.168.10.10',
                  contentPadding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(t.radiusInput),
                    borderSide: BorderSide(color: t.borderDefault),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(t.radiusInput),
                    borderSide: BorderSide(color: t.borderDefault),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(t.radiusInput),
                    borderSide: BorderSide(color: t.borderFocused, width: 1.2),
                  ),
                ),
                onSubmitted: (_) => onConnectToggle(),
              ),
            ),
            const SizedBox(width: 6),
            Tooltip(
              message: '高级连接设置（端口 / Token / 自动重连 / 动效）',
              child: InkWell(
                onTap: () => _showAdvancedConnDialog(context),
                borderRadius: BorderRadius.circular(t.radiusInput),
                child: Container(
                  height: 29,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: t.surfaceInput,
                    borderRadius: BorderRadius.circular(t.radiusInput),
                    border: Border.all(color: t.borderDefault),
                  ),
                  child: Center(
                    child: Text(
                      ':${ctrlPortCtrl.text.isEmpty ? "9000" : ctrlPortCtrl.text}',
                      style: t.mono(fontSize: 11, color: t.textSecondary),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Tooltip(
              message: discoveredBoards.isNotEmpty
                  ? '自动发现 ${discoveredBoards.length} 台设备（点击查看或重扫）'
                  : '自动检测局域网开发板',
              child: InkWell(
                onTap: onOpenDiscovery,
                hoverColor: t.surfaceHover,
                borderRadius: BorderRadius.circular(t.radiusInput),
                child: Container(
                  height: 29,
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  decoration: BoxDecoration(
                    color: t.surfaceInput,
                    borderRadius: BorderRadius.circular(t.radiusInput),
                    border: Border.all(
                      color: discoveredBoards.isNotEmpty ? t.accentPrimary : t.borderDefault,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (scanningBoards)
                        SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.6,
                            color: t.progressBar,
                          ),
                        )
                      else
                        Icon(
                          Icons.radar_rounded,
                          size: 14,
                          color: discoveredBoards.isNotEmpty ? t.textPrimary : t.textSecondary,
                        ),
                      if (discoveredBoards.isNotEmpty) ...[
                        const SizedBox(width: 4),
                        Text(
                          '${discoveredBoards.length}',
                          style: t.mono(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: t.textPrimary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            // Connect / Disconnect button (solid black when disconnected, crisp outline when connected)
            InkWell(
              onTap: connecting ? null : onConnectToggle,
              borderRadius: BorderRadius.circular(t.radiusInput),
              child: AnimatedContainer(
                duration: reduceMotion
                    ? Duration.zero
                    : MandaraTokens.smoothDuration,
                curve: MandaraTokens.smoothCurve,
                height: 29,
                padding: const EdgeInsets.symmetric(horizontal: 11),
                decoration: BoxDecoration(
                  color: connected ? t.surfacePanel : t.accentPrimary,
                  borderRadius: BorderRadius.circular(t.radiusInput),
                  border: Border.all(
                    color: connected ? t.borderDefault : t.accentPrimary,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: connected ? statusColor : t.textOnAccent,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      connected
                          ? '断开'
                          : connecting
                              ? '连接中...'
                              : '连接',
                      style: t.ui(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: connected ? t.textPrimary : t.textOnAccent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            // RTT readout
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
              decoration: BoxDecoration(
                color: t.surfaceInput,
                borderRadius: BorderRadius.circular(t.radiusInput),
                border: Border.all(color: t.borderSubtle),
              ),
              child: Text(
                rttMs != null ? '$rttMs ms' : '-- ms',
                style: t.mono(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: rttMs != null ? t.textPrimary : t.textMuted,
                ),
              ),
            ),
            if (isSim) ...[
              const SizedBox(width: 6),
              StatusPill(
                label: 'SIM',
                foreground: t.textOnAccent,
                background: t.accentPrimary,
                borderColor: t.accentPrimary,
                tooltip: '模拟模式：insmod/rmmod/dmesg/杀系统进程均为模拟返回',
              ),
            ],

            // Thin vertical hairline divider
            Container(
              width: 1,
              height: 20,
              margin: const EdgeInsets.symmetric(horizontal: 10),
              color: t.borderDefault,
            ),

            // Telemetry dashboard: gets full remaining width without stealing space or shifting right buttons.
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (connected && ipChip != null) ...[
                        StatusPill(
                          label: ipChip,
                          icon: Icons.lan_outlined,
                          foreground: t.textPrimary,
                          background: t.surfaceInput,
                          borderColor: t.borderDefault,
                          tooltip: '点击复制板端 IP\n${telemetry!.ips.join('\n')}',
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: ipChip));
                            onCopyToast('已复制板端 IP：$ipChip');
                          },
                        ),
                        const SizedBox(width: 6),
                      ],
                      if (connected && primaryNic != null) ...[
                        StatusPill(
                          label: primaryNic.isUp
                              ? '${primaryNic.name} UP${primaryNic.speedMbps > 0 ? " ${primaryNic.speedMbps}M" : ""}'
                              : '${primaryNic.name} DOWN',
                          leadingDotColor: primaryNic.isUp ? t.textPrimary : t.statusDanger,
                          foreground: primaryNic.isUp ? t.textPrimary : t.statusDanger,
                          background: primaryNic.isUp ? t.surfaceInput : t.statusDangerSoft,
                          borderColor: primaryNic.isUp
                              ? t.borderDefault
                              : t.statusDanger.withValues(alpha: 0.4),
                          tooltip: '网口状态: ${primaryNic.operState}'
                              ' · 载波: ${primaryNic.carrier == 1 ? "已连通" : primaryNic.carrier == 0 ? "断开" : "未知"}',
                        ),
                        const SizedBox(width: 10),
                      ],
                      if (!connected && discoveredBoards.isNotEmpty) ...[
                        StatusPill(
                          label: '发现 ${discoveredBoards.first.host}'
                              ' (${discoveredBoards.first.arch}${discoveredBoards.first.sim ? " · SIM" : ""})'
                              '${discoveredBoards.length > 1 ? " 等${discoveredBoards.length}台" : ""}',
                          icon: Icons.radar_rounded,
                          foreground: t.textPrimary,
                          background: t.surfaceInput,
                          borderColor: t.borderDefault,
                          tooltip: '点击一键连接 ${discoveredBoards.first.host}:${discoveredBoards.first.ctrlPort}',
                          onTap: () => onQuickConnectBoard(discoveredBoards.first),
                        ),
                        const SizedBox(width: 8),
                      ] else if (!connected)
                        IgnorePointer(
                          child: Text(
                            scanningBoards
                                ? '正在检测局域网开发板...'
                                : '未连接 · 点击雷达图标自动发现或手动输入 IP',
                            style: t.ui(fontSize: 11.5, color: t.textMuted),
                          ),
                        ),
                      for (int i = 0; i < disks.length && i < 2; i++) ...[
                        DiskMiniBar(disk: disks[i], reduceMotion: reduceMotion),
                        const SizedBox(width: 10),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),

            // Trailing utility icons
            IconButton(
              icon: const Icon(Icons.refresh_rounded, size: 16.5),
              color: connected ? t.textSecondary : t.textMuted,
              tooltip: '立即刷新仪表盘遥测',
              onPressed: connected ? onRefreshTelemetry : null,
              visualDensity: VisualDensity.compact,
            ),
            IconButton(
              icon: Icon(
                isDarkMode ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                size: 16,
              ),
              color: t.textSecondary,
              tooltip: isDarkMode ? '切换至浅色模式' : '切换至深色模式',
              onPressed: onToggleTheme,
              visualDensity: VisualDensity.compact,
            ),
            IconButton(
              icon: const Icon(Icons.tune_rounded, size: 16.5),
              color: t.textSecondary,
              tooltip: '连接与偏好设置',
              onPressed: () => _showAdvancedConnDialog(context),
              visualDensity: VisualDensity.compact,
            ),

            // Divider before integrated native window controls
            Container(
              width: 1,
              height: 18,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              color: t.borderDefault,
            ),
            _WindowCaptionButton(
              icon: Icons.remove_rounded,
              tooltip: '最小化',
              onTap: WindowControls.minimize,
            ),
            ValueListenableBuilder<bool>(
              valueListenable: WindowControls.isMaximized,
              builder: (_, maxed, _) => _WindowCaptionButton(
                icon: maxed ? Icons.filter_none_rounded : Icons.crop_square_rounded,
                iconSize: maxed ? 12.5 : 14,
                tooltip: maxed ? '还原' : '最大化',
                onTap: WindowControls.toggleMaximize,
              ),
            ),
            _WindowCaptionButton(
              icon: Icons.close_rounded,
              tooltip: '关闭',
              isClose: true,
              onTap: WindowControls.close,
            ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WindowCaptionButton extends StatefulWidget {
  const _WindowCaptionButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.isClose = false,
    this.iconSize = 15.5,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool isClose;
  final double iconSize;

  @override
  State<_WindowCaptionButton> createState() => _WindowCaptionButtonState();
}

class _WindowCaptionButtonState extends State<_WindowCaptionButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    final bg = _hover
        ? (widget.isClose ? const Color(0xFFDC2626) : t.surfaceHover)
        : Colors.transparent;
    final fg = _hover && widget.isClose ? Colors.white : t.textPrimary;

    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            width: 34,
            height: 30,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(t.radiusInput),
            ),
            alignment: Alignment.center,
            child: Icon(widget.icon, size: widget.iconSize, color: fg),
          ),
        ),
      ),
    );
  }
}

class _LabeledField extends StatelessWidget {
  const _LabeledField({
    required this.label,
    required this.controller,
    required this.hint,
    this.obscure = false,
  });

  final String label;
  final TextEditingController controller;
  final String hint;
  final bool obscure;

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: t.ui(fontSize: 11, color: t.textSecondary)),
        const SizedBox(height: 4),
        TextField(
          controller: controller,
          obscureText: obscure,
          style: t.mono(fontSize: 12),
          decoration: InputDecoration(hintText: hint),
        ),
      ],
    );
  }
}
