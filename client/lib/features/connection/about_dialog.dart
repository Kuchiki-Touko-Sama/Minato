import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/mandara_theme.dart';
import '../../shared/mandara_widgets.dart';

const String kMinatoRepoUrl = 'https://github.com/Kuchiki-Touko-Sama/Minato';

Future<void> showMinatoAboutDialog(
  BuildContext context, {
  required ValueChanged<String> onNotice,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _MinatoAboutDialogBody(onNotice: onNotice),
  );
}

class _MinatoAboutDialogBody extends StatelessWidget {
  const _MinatoAboutDialogBody({required this.onNotice});

  final ValueChanged<String> onNotice;

  Future<void> _openRepo() async {
    try {
      if (Platform.isWindows) {
        await Process.start('cmd', ['/c', 'start', '', kMinatoRepoUrl]);
      } else if (Platform.isMacOS) {
        await Process.start('open', [kMinatoRepoUrl]);
      } else if (Platform.isLinux) {
        await Process.start('xdg-open', [kMinatoRepoUrl]);
      }
    } catch (_) {
      onNotice('无法自动打开浏览器，请点击复制仓库地址');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    return MandaraDialogShell(
      maxWidth: 500,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Logo + Title + Version
          Row(
            children: [
              const AppBrandLogo(size: 56),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Minato',
                          style: t.display(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.3,
                          ),
                        ),
                        const SizedBox(width: 8),
                        StatusPill(
                          label: 'v0.1.0',
                          foreground: t.textSecondary,
                          background: t.surfaceInput,
                          borderColor: t.borderDefault,
                          fontSize: 10,
                        ),
                        const SizedBox(width: 5),
                        StatusPill(
                          label: 'MIT License',
                          foreground: t.textMuted,
                          background: t.surfaceInput,
                          borderColor: t.borderSubtle,
                          fontSize: 10,
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '面向 RK3588 的双栏快传与实验控制工作台',
                      style: t.ui(fontSize: 12.5, color: t.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Polished project description
          Text(
            '本项目为河北大学嵌入式开发课程设计作品，旨在打造一款面向日常嵌入式 Linux 开发与实验教学的高效桌面工具。'
            '应用将双栏文件快传与断点续传、哈希校验、ELF 架构检测、实时程序运行与强杀、进程端口排查及内核模块管理集成于同一界面，减少多工具切换带来的割裂感。',
            style: t.ui(fontSize: 12.5, color: t.textPrimary, height: 1.55),
          ),
          const SizedBox(height: 14),
          // Compact project metadata card
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: t.surfaceInput,
              borderRadius: BorderRadius.circular(t.radiusCard),
              border: Border.all(color: t.borderSubtle),
            ),
            child: Column(
              children: [
                _InfoRow(label: '所属课程', value: '河北大学 · 嵌入式开发课程设计', mono: false),
                const SizedBox(height: 6),
                _InfoRow(label: '目标硬件', value: 'ElfBoard ELF 2 (RK3588 / aarch64 / Buildroot)', mono: true),
                const SizedBox(height: 6),
                _InfoRow(label: '技术架构', value: 'Flutter Desktop  +  Go 静态守护进程 (rk-xferd)', mono: true),
                const SizedBox(height: 6),
                _InfoRow(label: '通信通道', value: 'TCP :9000 NDJSON · :9001 RKXF · UDP :9002 发现', mono: true),
                const SizedBox(height: 6),
                _InfoRow(label: '内置字体', value: 'Maple Mono v7.9 (SIL OFL)', mono: true),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // GitHub repository row
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: t.surfacePanel,
              borderRadius: BorderRadius.circular(t.radiusInput),
              border: Border.all(color: t.borderDefault),
            ),
            child: Row(
              children: [
                Icon(Icons.code_rounded, size: 15, color: t.textSecondary),
                const SizedBox(width: 8),
                Expanded(
                  child: SelectableText(
                    kMinatoRepoUrl,
                    style: t.mono(fontSize: 11, color: t.textPrimary),
                  ),
                ),
                const SizedBox(width: 6),
                Tooltip(
                  message: '复制仓库地址',
                  child: InkWell(
                    onTap: () {
                      Clipboard.setData(const ClipboardData(text: kMinatoRepoUrl));
                      onNotice('已复制仓库地址');
                    },
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(Icons.copy_rounded, size: 14, color: t.textSecondary),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              MandaraButton(
                label: '开源许可',
                icon: Icons.gavel_outlined,
                onPressed: () {
                  showLicensePage(
                    context: context,
                    applicationName: 'Minato',
                    applicationVersion: 'v0.1.0',
                    applicationIcon: const Padding(
                      padding: EdgeInsets.all(8),
                      child: AppBrandLogo(size: 48),
                    ),
                    applicationLegalese: '© 2026 Kuchiki-Touko-Sama · MIT License',
                  );
                },
              ),
              const SizedBox(width: 8),
              MandaraButton(
                label: '打开 GitHub',
                icon: Icons.open_in_new_rounded,
                onPressed: _openRepo,
              ),
              const SizedBox(width: 8),
              MandaraButton(
                label: '关闭',
                tone: MandaraButtonTone.primary,
                filled: true,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    required this.mono,
  });

  final String label;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 66,
          child: Text(
            label,
            style: t.ui(fontSize: 11, fontWeight: FontWeight.w500, color: t.textMuted),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: mono
                ? t.mono(fontSize: 11, color: t.textPrimary)
                : t.ui(fontSize: 11.5, color: t.textPrimary),
          ),
        ),
      ],
    );
  }
}
