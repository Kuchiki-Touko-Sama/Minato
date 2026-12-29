import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../core/protocol/models.dart';
import '../../core/theme/mandara_theme.dart';
import '../../shared/formatters.dart';
import '../../shared/mandara_widgets.dart';
import 'verify_controller.dart';

class VerifyTab extends StatelessWidget {
  const VerifyTab({
    super.key,
    required this.controller,
    required this.canCompare,
    required this.onCompare,
    required this.onCopyToast,
  });

  final VerifyController controller;
  final bool canCompare;
  final VoidCallback onCompare;
  final ValueChanged<String> onCopyToast;

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    final latest = controller.latest;
    final history = controller.history;

    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                Text('算法', style: t.ui(fontSize: 11.5, color: t.textSecondary)),
                const SizedBox(width: 8),
                for (final a in ['sha256', 'md5', 'crc32']) ...[
                  StatusPill(
                    label: a.toUpperCase(),
                    foreground: controller.algo == a ? t.textOnAccent : t.textSecondary,
                    background: controller.algo == a ? t.accentPrimary : t.surfaceInput,
                    borderColor: controller.algo == a ? t.accentPrimary : t.borderDefault,
                    onTap: () => controller.setAlgo(a),
                  ),
                  const SizedBox(width: 6),
                ],
                const SizedBox(width: 8),
                MandaraButton(
                  label: controller.running ? '计算中...' : '对比校验',
                  icon: Icons.verified_outlined,
                  tone: MandaraButtonTone.primary,
                  filled: true,
                  compact: true,
                  onPressed: canCompare && !controller.running ? onCompare : null,
                ),
                if (controller.statusMsg != null) ...[
                  const SizedBox(width: 10),
                  Text(
                    controller.statusMsg!,
                    style: t.mono(fontSize: 11, color: t.accentSecondary),
                  ),
                ],
                const SizedBox(width: 16),
                Text('会话历史 ${history.length}/50',
                    style: t.mono(fontSize: 10.5, color: t.textMuted)),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: latest == null
                ? Center(
                    child: Text(
                      '请在左右双栏各选中一个文件后点击「对比校验」，或通过快传自动记录传后哈希',
                      style: t.ui(fontSize: 12, color: t.textMuted),
                    ),
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Latest detailed comparison
                      Expanded(
                        flex: 6,
                        child: _LatestVerifyCard(
                          record: latest,
                          onCopy: (text) {
                            Clipboard.setData(ClipboardData(text: text));
                            onCopyToast('已复制哈希值');
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      // History list
                      Expanded(
                        flex: 4,
                        child: Container(
                          decoration: BoxDecoration(
                            color: t.surfaceInput,
                            borderRadius: BorderRadius.circular(t.radiusCard),
                            border: Border.all(color: t.borderSubtle),
                          ),
                          child: ListView.builder(
                            itemCount: history.length,
                            itemBuilder: (ctx, i) {
                              final r = history[i];
                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  border: Border(bottom: BorderSide(color: t.borderSubtle)),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      r.isMatch ? Icons.check_circle_rounded : Icons.error_rounded,
                                      size: 14,
                                      color: r.isMatch ? t.statusSuccess : t.statusDanger,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        '${r.localName} · ${r.algo.toUpperCase()}',
                                        style: t.mono(fontSize: 11),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    Text(
                                      r.sourceLabel,
                                      style: t.ui(fontSize: 10, color: t.textMuted),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      formatClock(r.timestamp),
                                      style: t.mono(fontSize: 10, color: t.textMuted),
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
        ],
      ),
    );
  }
}

class _LatestVerifyCard extends StatelessWidget {
  const _LatestVerifyCard({required this.record, required this.onCopy});

  final VerifyRecord record;
  final ValueChanged<String> onCopy;

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    final match = record.isMatch;
    final accent = match ? t.statusSuccess : t.statusDanger;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: t.surfaceCard,
        borderRadius: BorderRadius.circular(t.radiusCard),
        border: Border.all(
          color: match ? t.borderDefault : accent.withValues(alpha: 0.45),
        ),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                StatusPill(
                  label: record.errorMsg != null
                      ? 'ERROR'
                      : match
                          ? 'HASH MATCH'
                          : 'HASH MISMATCH',
                  foreground: accent,
                  icon: match ? Icons.verified_rounded : Icons.gpp_bad_rounded,
                ),
                const SizedBox(width: 6),
                StatusPill(
                  label: record.algo.toUpperCase(),
                  foreground: t.textSecondary,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    formatBytes(record.size),
                    style: t.mono(fontSize: 11, color: t.textSecondary),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  record.sourceLabel,
                  style: t.ui(fontSize: 10.5, color: t.textMuted),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (record.errorMsg != null)
              Text(record.errorMsg!, style: t.mono(fontSize: 11.5, color: t.statusDanger))
            else ...[
              _HashBox(
                title: 'PC 本地 · ${record.localName}',
                hash: record.localHash,
                meta: '${record.localElapsedMs} ms · ${formatSpeed(record.localRateMbS)}',
                onCopy: () => onCopy(record.localHash),
              ),
              const SizedBox(height: 5),
              _HashBox(
                title: 'RK3588 板端 · ${record.remoteName}',
                hash: record.remoteHash,
                meta: '${record.remoteElapsedMs} ms · ${formatSpeed(record.remoteRateMbS)}',
                accent: match ? null : t.statusDanger,
                onCopy: () => onCopy(record.remoteHash),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HashBox extends StatelessWidget {
  const _HashBox({
    required this.title,
    required this.hash,
    required this.meta,
    required this.onCopy,
    this.accent,
  });

  final String title;
  final String hash;
  final String meta;
  final VoidCallback onCopy;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: t.surfaceInput,
        borderRadius: BorderRadius.circular(t.radiusInput),
        border: Border.all(color: accent?.withValues(alpha: 0.45) ?? t.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title,
                    style: t.ui(fontSize: 10.5, color: t.textSecondary),
                    overflow: TextOverflow.ellipsis),
              ),
              Text(meta, style: t.mono(fontSize: 10, color: t.textMuted)),
              const SizedBox(width: 6),
              InkWell(
                onTap: onCopy,
                child: Icon(Icons.copy_rounded, size: 13, color: t.textPrimary),
              ),
            ],
          ),
          const SizedBox(height: 2),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SelectableText(
              hash,
              style: t.mono(
                fontSize: 11,
                color: accent ?? t.textPrimary,
              ),
              maxLines: 1,
            ),
          ),
        ],
      ),
    );
  }
}
