import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../core/platform/window_controls.dart';
import '../core/protocol/models.dart';
import '../core/theme/mandara_theme.dart';
import 'formatters.dart';

/// Instant zero-slop drag & double-click maximize region for frameless Windows chrome.
class WindowDragArea extends StatefulWidget {
  const WindowDragArea({super.key, this.child});

  final Widget? child;

  @override
  State<WindowDragArea> createState() => _WindowDragAreaState();
}

class _WindowDragAreaState extends State<WindowDragArea> {
  DateTime? _lastClick;

  void _onPointerDown(PointerDownEvent event) {
    if (event.buttons != kPrimaryMouseButton) return;
    final now = DateTime.now();
    if (_lastClick != null &&
        now.difference(_lastClick!) <= const Duration(milliseconds: 350)) {
      _lastClick = null;
      WindowControls.toggleMaximize();
      return;
    }
    _lastClick = now;
    WindowControls.startDrag();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      child: widget.child ?? const SizedBox.expand(),
    );
  }
}

/// Rounded brand app logo loaded from the user's logo asset.
class AppBrandLogo extends StatelessWidget {
  const AppBrandLogo({super.key, this.size = 30});

  final double size;

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.28),
        border: Border.all(color: t.borderDefault),
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.asset(
        'assets/images/app_logo.png',
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => Container(
          color: t.accentPrimarySoft,
          alignment: Alignment.center,
          child: Icon(Icons.memory_rounded, size: size * 0.6, color: t.accentPrimary),
        ),
      ),
    );
  }
}

/// Mandara layered panel container with 1px hairline border (no BackdropFilter inside lists).
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.padding,
    this.borderRadius,
    this.backgroundColor,
    this.borderColor,
    this.borderWidth = 1.0,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double? borderRadius;
  final Color? backgroundColor;
  final Color? borderColor;
  final double borderWidth;

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: backgroundColor ?? t.surfacePanel,
        borderRadius: BorderRadius.circular(borderRadius ?? t.radiusPanel),
        border: Border.all(
          color: borderColor ?? t.borderDefault,
          width: borderWidth,
        ),
      ),
      child: child,
    );
  }
}

/// Compact pill badge for status labels, ELF architectures, ports, and [SIM].
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.foreground,
    this.background,
    this.borderColor,
    this.leadingDotColor,
    this.icon,
    this.mono = true,
    this.fontSize = 10.5,
    this.padding = const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    this.onTap,
    this.tooltip,
  });

  final String label;
  final Color foreground;
  final Color? background;
  final Color? borderColor;
  final Color? leadingDotColor;
  final IconData? icon;
  final bool mono;
  final double fontSize;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    Widget content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: background ?? foreground.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(t.radiusPill),
        border: Border.all(
          color: borderColor ?? foreground.withValues(alpha: 0.30),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leadingDotColor != null) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: leadingDotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
          ],
          if (icon != null) ...[
            Icon(icon, size: fontSize + 1.5, color: foreground),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: mono
                ? t.mono(
                    fontSize: fontSize,
                    fontWeight: FontWeight.w600,
                    color: foreground,
                  )
                : t.ui(
                    fontSize: fontSize,
                    fontWeight: FontWeight.w600,
                    color: foreground,
                  ),
          ),
        ],
      ),
    );
    if (onTap != null) {
      final isSolidAccent = background == t.accentPrimary;
      content = InkWell(
        onTap: onTap,
        hoverColor: isSolidAccent
            ? t.textOnAccent.withValues(alpha: 0.16)
            : t.surfaceHover,
        highlightColor: isSolidAccent
            ? t.textOnAccent.withValues(alpha: 0.22)
            : t.surfaceHover.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(t.radiusPill),
        child: content,
      );
    }
    if (tooltip != null) {
      content = Tooltip(message: tooltip!, child: content);
    }
    return content;
  }
}

enum MandaraButtonTone { neutral, primary, amber, danger, warm }

/// Crisp flat desktop button matching Mandara Corniche hairline styling.
class MandaraButton extends StatelessWidget {
  const MandaraButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.tone = MandaraButtonTone.neutral,
    this.filled = false,
    this.pill = false,
    this.compact = false,
    this.tooltip,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final MandaraButtonTone tone;
  final bool filled;
  final bool pill;
  final bool compact;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    final enabled = onPressed != null;

    final accent = switch (tone) {
      MandaraButtonTone.primary => t.accentPrimary,
      MandaraButtonTone.amber => t.statusWarning,
      MandaraButtonTone.danger => t.statusDanger,
      MandaraButtonTone.warm => t.accentWarmAction,
      MandaraButtonTone.neutral => t.textPrimary,
    };

    final Color bg;
    final Color fg;
    final Color border;
    if (!enabled) {
      bg = t.surfaceInput.withValues(alpha: 0.7);
      fg = t.textMuted;
      border = t.borderSubtle;
    } else if (filled && tone != MandaraButtonTone.neutral) {
      bg = accent;
      fg = tone == MandaraButtonTone.danger ? Colors.white : t.textOnAccent;
      border = accent;
    } else if (tone == MandaraButtonTone.danger) {
      bg = t.statusDangerSoft;
      fg = t.statusDanger;
      border = t.statusDanger.withValues(alpha: 0.45);
    } else if (tone == MandaraButtonTone.primary || tone == MandaraButtonTone.warm) {
      bg = t.accentPrimary;
      fg = t.textOnAccent;
      border = t.accentPrimary;
    } else {
      bg = t.surfacePanel;
      fg = t.textPrimary;
      border = t.borderDefault;
    }

    final radius = pill ? t.radiusPill : t.radiusInput;
    final pad = compact
        ? const EdgeInsets.symmetric(horizontal: 9, vertical: 4)
        : const EdgeInsets.symmetric(horizontal: 11, vertical: 6);

    Widget btn = Material(
      color: bg,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        onTap: onPressed,
        hoverColor: filled && tone != MandaraButtonTone.neutral
            ? Colors.white.withValues(alpha: 0.12)
            : t.surfaceHover,
        borderRadius: BorderRadius.circular(radius),
        child: Container(
          padding: pad,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: compact ? 13 : 14.5, color: fg),
                if (label.isNotEmpty) const SizedBox(width: 5),
              ],
              if (label.isNotEmpty)
                Text(
                  label,
                  style: t.ui(
                    fontSize: compact ? 11.5 : 12,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (tooltip != null) {
      btn = Tooltip(message: tooltip!, child: btn);
    }
    return btn;
  }
}

/// Mandara dual-bar mini disk indicator (WORKDIR / ROOT).
class DiskMiniBar extends StatelessWidget {
  const DiskMiniBar({
    super.key,
    required this.disk,
    required this.reduceMotion,
    this.width = 118,
  });

  final DiskInfo disk;
  final bool reduceMotion;
  final double width;

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    final pct = disk.pct.clamp(0.0, 100.0);
    final Color barColor = pct >= 95
        ? t.statusDanger
        : t.progressBar;

    final tooltip = '${disk.label} (${disk.mount})\n'
        '已用: ${formatBytes(disk.used)} / 总量: ${formatBytes(disk.total)}\n'
        '剩余: ${formatBytes(disk.avail)} (${pct.toStringAsFixed(1)}%)';

    return Tooltip(
      message: tooltip,
      child: SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  disk.label,
                  style: t.ui(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: t.textSecondary,
                    letterSpacing: 0.4,
                  ),
                ),
                const Spacer(),
                Text(
                  '${formatBytes(disk.avail)} 空',
                  style: t.mono(fontSize: 10, color: t.textPrimary),
                ),
              ],
            ),
            const SizedBox(height: 3),
            ClipRRect(
              borderRadius: BorderRadius.circular(t.radiusPill),
              child: Container(
                height: 5,
                color: t.surfaceInput,
                alignment: Alignment.centerLeft,
                child: AnimatedFractionallySizedBox(
                  duration: reduceMotion
                      ? Duration.zero
                      : MandaraTokens.smoothDuration,
                  curve: MandaraTokens.smoothCurve,
                  widthFactor: pct / 100.0,
                  child: Container(
                    decoration: BoxDecoration(
                      color: barColor,
                      borderRadius: BorderRadius.circular(t.radiusPill),
                    ),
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

/// Modal shell with subtle blur (only for floating modal dialogs per perf guidelines).
class MandaraDialogShell extends StatelessWidget {
  const MandaraDialogShell({
    super.key,
    required this.child,
    this.borderColor,
    this.maxWidth = 480,
  });

  final Widget child;
  final Color? borderColor;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(t.radiusPanel),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(
            constraints: BoxConstraints(maxWidth: maxWidth),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: t.surfaceCard.withValues(alpha: 0.96),
              borderRadius: BorderRadius.circular(t.radiusPanel),
              border: Border.all(color: borderColor ?? t.borderDefault),
              boxShadow: [
                BoxShadow(
                  color: t.shadowColor,
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Material(
              type: MaterialType.transparency,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// ELF architecture mismatch / warning dialog (PRD FR-05).
Future<bool?> showElfMismatchDialog(
  BuildContext context, {
  required String fileName,
  required ElfCheckResult elf,
  required bool blockRunMode,
}) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) {
      final t = ctx.mandara;
      final isDanger = elf.compat == ElfCompat.mismatch;
      final accent = isDanger ? t.statusDanger : t.statusWarning;
      return MandaraDialogShell(
        borderColor: accent.withValues(alpha: 0.55),
        maxWidth: 510,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: accent.withValues(alpha: 0.45)),
                  ),
                  child: Icon(
                    isDanger ? Icons.warning_amber_rounded : Icons.info_outline_rounded,
                    color: accent,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        blockRunMode
                            ? '已拦截：ELF 架构与目标板卡不兼容'
                            : (isDanger ? '检测到 ELF 架构不匹配' : 'ELF 架构提示'),
                        style: t.ui(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: t.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        fileName,
                        style: t.mono(fontSize: 11.5, color: t.textSecondary),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: t.surfaceInput,
                borderRadius: BorderRadius.circular(t.radiusCard),
                border: Border.all(color: t.borderSubtle),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('文件架构', style: t.ui(fontSize: 11, color: t.textMuted)),
                        const SizedBox(height: 4),
                        Text(
                          '${elf.machineName} (${elf.machineHex})',
                          style: t.mono(fontSize: 12.5, fontWeight: FontWeight.w700, color: accent),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${elf.elfClass} · ${elf.endian}',
                          style: t.mono(fontSize: 11, color: t.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.compare_arrows_rounded, color: t.textMuted, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('目标板卡', style: t.ui(fontSize: 11, color: t.textMuted)),
                        const SizedBox(height: 4),
                        Text(
                          'ARM64 / aarch64 (0x00B7)',
                          style: t.mono(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: t.statusSuccess,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'ElfBoard ELF 2 · RK3588',
                          style: t.mono(fontSize: 11, color: t.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              elf.message,
              style: t.ui(fontSize: 12.5, color: t.textSecondary, height: 1.5),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (!blockRunMode)
                  MandaraButton(
                    label: '仍作为普通文件上传',
                    tone: MandaraButtonTone.amber,
                    onPressed: () => Navigator.of(ctx).pop(true),
                  ),
                const SizedBox(width: 8),
                MandaraButton(
                  label: blockRunMode ? '我知道了' : '取消上传',
                  tone: MandaraButtonTone.primary,
                  filled: true,
                  onPressed: () => Navigator.of(ctx).pop(false),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = '确认',
  String cancelLabel = '取消',
  MandaraButtonTone tone = MandaraButtonTone.danger,
}) async {
  final res = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final t = ctx.mandara;
      return MandaraDialogShell(
        maxWidth: 420,
        borderColor: tone == MandaraButtonTone.danger
            ? t.statusDanger.withValues(alpha: 0.45)
            : t.borderDefault,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: t.ui(fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            Text(message, style: t.ui(fontSize: 12.5, color: t.textSecondary, height: 1.45)),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                MandaraButton(
                  label: cancelLabel,
                  onPressed: () => Navigator.of(ctx).pop(false),
                ),
                const SizedBox(width: 8),
                MandaraButton(
                  label: confirmLabel,
                  tone: tone,
                  filled: true,
                  onPressed: () => Navigator.of(ctx).pop(true),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
  return res == true;
}

Future<String?> showInputDialog(
  BuildContext context, {
  required String title,
  required String hint,
  String initialValue = '',
  String confirmLabel = '确定',
}) async {
  final res = await showDialog<String>(
    context: context,
    builder: (_) => _InputDialogBody(
      title: title,
      hint: hint,
      initialValue: initialValue,
      confirmLabel: confirmLabel,
    ),
  );
  return (res == null || res.isEmpty) ? null : res;
}

class _InputDialogBody extends StatefulWidget {
  const _InputDialogBody({
    required this.title,
    required this.hint,
    required this.initialValue,
    required this.confirmLabel,
  });

  final String title;
  final String hint;
  final String initialValue;
  final String confirmLabel;

  @override
  State<_InputDialogBody> createState() => _InputDialogBodyState();
}

class _InputDialogBodyState extends State<_InputDialogBody> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    return MandaraDialogShell(
      maxWidth: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.title, style: t.ui(fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            autofocus: true,
            style: t.mono(fontSize: 12.5),
            decoration: InputDecoration(hintText: widget.hint),
            onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              MandaraButton(
                label: '取消',
                onPressed: () => Navigator.of(context).pop(null),
              ),
              const SizedBox(width: 8),
              MandaraButton(
                label: widget.confirmLabel,
                tone: MandaraButtonTone.primary,
                filled: true,
                onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class UploadOptionsResult {
  const UploadOptionsResult({
    required this.overwrite,
    required this.ensureExec,
    required this.autoRun,
    required this.runArgs,
    required this.algo,
  });

  final bool overwrite;
  final bool ensureExec;
  final bool autoRun;
  final String runArgs;
  final String algo;
}

Future<UploadOptionsResult?> showUploadOptionsDialog(
  BuildContext context, {
  required String fileName,
  required String targetRemotePath,
  required ElfCheckResult elf,
  required String defaultAlgo,
}) {
  return showDialog<UploadOptionsResult>(
    context: context,
    builder: (_) => _UploadOptionsDialogBody(
      fileName: fileName,
      targetRemotePath: targetRemotePath,
      elf: elf,
      defaultAlgo: defaultAlgo,
    ),
  );
}

class _UploadOptionsDialogBody extends StatefulWidget {
  const _UploadOptionsDialogBody({
    required this.fileName,
    required this.targetRemotePath,
    required this.elf,
    required this.defaultAlgo,
  });

  final String fileName;
  final String targetRemotePath;
  final ElfCheckResult elf;
  final String defaultAlgo;

  @override
  State<_UploadOptionsDialogBody> createState() =>
      _UploadOptionsDialogBodyState();
}

class _UploadOptionsDialogBodyState extends State<_UploadOptionsDialogBody> {
  bool _overwrite = false;
  late bool _ensureExec;
  bool _autoRun = false;
  late String _algo;
  late final TextEditingController _argsCtrl;

  @override
  void initState() {
    super.initState();
    _ensureExec = widget.elf.isElf && widget.elf.compat == ElfCompat.ok;
    _algo = widget.defaultAlgo;
    _argsCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _argsCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    final elf = widget.elf;
    final canAutoRun = elf.isElf && elf.compat == ElfCompat.ok;
    return MandaraDialogShell(
      maxWidth: 460,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.upload_rounded, color: t.accentPrimary, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '上传配置：${widget.fileName}',
                  style: t.ui(fontSize: 13.5, fontWeight: FontWeight.w700),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '目标: ${widget.targetRemotePath}',
            style: t.mono(fontSize: 11.5, color: t.textSecondary),
          ),
          if (elf.isElf) ...[
            const SizedBox(height: 8),
            StatusPill(
              label: '${elf.machineName} (${elf.machineHex}) · ${elf.elfClass}',
              foreground: elf.compat == ElfCompat.ok
                  ? t.statusSuccess
                  : elf.compat == ElfCompat.mismatch
                      ? t.statusDanger
                      : t.statusWarning,
              icon: elf.compat == ElfCompat.ok
                  ? Icons.check_circle_outline_rounded
                  : Icons.warning_amber_rounded,
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Text('校验算法', style: t.ui(fontSize: 12, color: t.textSecondary)),
              const SizedBox(width: 10),
              for (final opt in ['sha256', 'md5', 'crc32']) ...[
                StatusPill(
                  label: opt.toUpperCase(),
                  foreground: _algo == opt ? t.textOnAccent : t.textSecondary,
                  background: _algo == opt ? t.accentPrimary : t.surfaceInput,
                  borderColor: _algo == opt ? t.accentPrimary : t.borderDefault,
                  onTap: () => setState(() => _algo = opt),
                ),
                const SizedBox(width: 6),
              ],
            ],
          ),
          const SizedBox(height: 10),
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text('重新覆盖（跳过 .rkpart 断点续传）', style: t.ui(fontSize: 12)),
            value: _overwrite,
            onChanged: (v) => setState(() => _overwrite = v ?? false),
          ),
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text('上传后标记可执行（chmod +x）', style: t.ui(fontSize: 12)),
            value: _ensureExec,
            onChanged: (v) => setState(() => _ensureExec = v ?? false),
          ),
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(
              canAutoRun ? '上传完成后自动运行（校验通过后触发）' : '上传完成后自动运行（仅限 ARM64 ELF）',
              style: t.ui(
                fontSize: 12,
                color: canAutoRun ? t.textPrimary : t.textMuted,
              ),
            ),
            value: _autoRun,
            onChanged: canAutoRun
                ? (v) => setState(() {
                      _autoRun = v ?? false;
                      if (_autoRun) _ensureExec = true;
                    })
                : null,
          ),
          if (_autoRun) ...[
            const SizedBox(height: 6),
            TextField(
              controller: _argsCtrl,
              style: t.mono(fontSize: 12),
              decoration: const InputDecoration(
                hintText: '运行参数（例如 --port 8080 "hello world"）',
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              MandaraButton(
                label: '取消',
                onPressed: () => Navigator.of(context).pop(null),
              ),
              const SizedBox(width: 8),
              MandaraButton(
                label: '开始上传',
                icon: Icons.rocket_launch_rounded,
                tone: MandaraButtonTone.primary,
                filled: true,
                onPressed: () => Navigator.of(context).pop(
                  UploadOptionsResult(
                    overwrite: _overwrite,
                    ensureExec: _ensureExec,
                    autoRun: _autoRun,
                    runArgs: _argsCtrl.text.trim(),
                    algo: _algo,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
