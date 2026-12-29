import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/protocol/models.dart';
import '../../core/theme/mandara_theme.dart';
import '../../shared/formatters.dart';
import '../../shared/mandara_widgets.dart';
import 'transfer_controller.dart';

class TransferQueueTab extends StatelessWidget {
  const TransferQueueTab({
    super.key,
    required this.controller,
    required this.reduceMotion,
  });

  final TransferController controller;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    final tasks = controller.tasks;
    final samples = controller.speedSamples;
    final peak = samples.fold<double>(0.5, (m, s) => math.max(m, s.mbPerSec));
    final displaySpeed = controller.hasRunningTask
        ? controller.currentSpeedMbS
        : controller.lastMeasuredSpeedMbS;
    final speedLabel = controller.hasRunningTask
        ? formatSpeed(displaySpeed)
        : (displaySpeed > 0 ? '最近 ${formatSpeed(displaySpeed)}' : '0.0 MB/s');

    return Padding(
      padding: const EdgeInsets.all(10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Left: task rows
          Expanded(
            flex: 7,
            child: Column(
              children: [
                Row(
                  children: [
                    Text('传输任务 (${tasks.length})',
                        style: t.ui(fontSize: 12, fontWeight: FontWeight.w600, color: t.textSecondary)),
                    const Spacer(),
                    MandaraButton(
                      label: '清理已完成',
                      icon: Icons.cleaning_services_outlined,
                      compact: true,
                      onPressed: tasks.any((e) =>
                              e.status == TransferStatus.completed ||
                              e.status == TransferStatus.canceled)
                          ? controller.clearFinished
                          : null,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: tasks.isEmpty
                      ? Center(
                          child: Text(
                            '队列空闲 · 双击或拖拽文件发起高速分片快传（支持 .rkpart 断点续传）',
                            style: t.ui(fontSize: 12, color: t.textMuted),
                          ),
                        )
                      : ListView.separated(
                          itemCount: tasks.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 6),
                          itemBuilder: (ctx, i) => _TaskRow(
                            task: tasks[i],
                            reduceMotion: reduceMotion,
                            onPause: () => controller.pauseTask(tasks[i].id),
                            onResume: () => controller.resumeTask(tasks[i].id),
                            onCancel: () => controller.cancelTask(tasks[i].id),
                          ),
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),

          // Right: 60s throughput sparkline chart
          Expanded(
            flex: 3,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: t.surfaceInput,
                borderRadius: BorderRadius.circular(t.radiusCard),
                border: Border.all(color: t.borderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          '吞吐速率（最近 60s）',
                          style: t.ui(fontSize: 11, fontWeight: FontWeight.w600, color: t.textSecondary),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        speedLabel,
                        style: t.mono(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: t.progressBar,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(
                        '峰值 ${formatSpeed(samples.fold<double>(0.0, (m, s) => math.max(m, s.mbPerSec)))}',
                        style: t.mono(fontSize: 9.5, color: t.textMuted),
                      ),
                      const Spacer(),
                      Text(
                        '-60s → 现在',
                        style: t.mono(fontSize: 9.5, color: t.textMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Expanded(
                    child: CustomPaint(
                      painter: _ThroughputPainter(
                        samples: samples,
                        maxVal: peak,
                        lineColor: t.progressBar,
                        gridColor: t.borderDefault,
                        labelColor: t.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TaskRow extends StatelessWidget {
  const _TaskRow({
    required this.task,
    required this.reduceMotion,
    required this.onPause,
    required this.onResume,
    required this.onCancel,
  });

  final TransferTaskModel task;
  final bool reduceMotion;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    final pct = task.progress;
    final isUp = task.direction == TransferDirection.upload;

    final (statusLabel, accent, barColor) = switch (task.status) {
      TransferStatus.queued => ('排队中', t.textSecondary, t.progressBar.withValues(alpha: 0.4)),
      TransferStatus.running => ('传输中', t.textPrimary, t.progressBar),
      TransferStatus.paused => ('已暂停', t.textSecondary, t.textMuted),
      TransferStatus.verifying => ('校验中', t.textPrimary, t.progressBar),
      TransferStatus.completed => ('已完成', t.statusSuccess, t.progressBar),
      TransferStatus.failed => ('失败', t.statusDanger, t.statusDanger),
      TransferStatus.canceled => ('已取消', t.textMuted, t.textMuted),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: t.surfaceCard,
        borderRadius: BorderRadius.circular(t.radiusCard),
        border: Border.all(
          color: task.status == TransferStatus.failed
              ? t.statusDanger.withValues(alpha: 0.45)
              : t.borderDefault,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isUp ? Icons.upload_rounded : Icons.download_rounded,
                size: 15,
                color: isUp ? t.accentPrimary : t.accentSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  task.fileName,
                  style: t.mono(fontSize: 12, fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (task.resumeOffset > 0) ...[
                StatusPill(
                  label: '续传 @ ${formatBytes(task.resumeOffset)}',
                  foreground: t.accentSecondary,
                  fontSize: 9.5,
                ),
                const SizedBox(width: 6),
              ],
              StatusPill(
                label: statusLabel,
                foreground: accent,
                fontSize: 10,
              ),
              const SizedBox(width: 8),
              if (task.status == TransferStatus.running)
                Text(
                  '${formatSpeed(task.speedMbS)} · ETA ${formatEta(task.etaSeconds)}',
                  style: t.mono(fontSize: 11, color: t.textSecondary),
                )
              else if (task.status == TransferStatus.completed && task.lastRateMbS > 0)
                Text(
                  '${formatBytes(task.totalSize)} · ${formatSpeed(task.lastRateMbS)}',
                  style: t.mono(fontSize: 11, color: t.textSecondary),
                )
              else
                Text(
                  '${formatBytes(task.transferredBytes)} / ${formatBytes(task.totalSize)}',
                  style: t.mono(fontSize: 11, color: t.textSecondary),
                ),
              const SizedBox(width: 8),
              if (task.status == TransferStatus.running || task.status == TransferStatus.queued)
                IconButton(
                  icon: const Icon(Icons.pause_rounded, size: 16),
                  tooltip: '暂停',
                  onPressed: onPause,
                  visualDensity: VisualDensity.compact,
                ),
              if (task.status == TransferStatus.paused || task.status == TransferStatus.failed)
                IconButton(
                  icon: const Icon(Icons.play_arrow_rounded, size: 16),
                  color: t.accentPrimary,
                  tooltip: '继续 / 续传',
                  onPressed: onResume,
                  visualDensity: VisualDensity.compact,
                ),
              if (task.status != TransferStatus.completed && task.status != TransferStatus.canceled)
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 15),
                  color: t.statusDanger,
                  tooltip: '取消',
                  onPressed: onCancel,
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          const SizedBox(height: 6),
          // Thick rounded Mandara-style progress bar
          ClipRRect(
            borderRadius: BorderRadius.circular(t.radiusPill),
            child: Container(
              height: 8,
              color: t.surfaceInput,
              alignment: Alignment.centerLeft,
              child: AnimatedFractionallySizedBox(
                duration: reduceMotion ? Duration.zero : MandaraTokens.smoothDuration,
                curve: MandaraTokens.smoothCurve,
                widthFactor: pct,
                child: Container(
                  decoration: BoxDecoration(
                    color: barColor,
                    borderRadius: BorderRadius.circular(t.radiusPill),
                  ),
                ),
              ),
            ),
          ),
          if (task.errorMsg != null) ...[
            const SizedBox(height: 4),
            Text(
              task.errorMsg!,
              style: t.mono(fontSize: 10.5, color: t.statusDanger),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}

class _ThroughputPainter extends CustomPainter {
  const _ThroughputPainter({
    required this.samples,
    required this.maxVal,
    required this.lineColor,
    required this.gridColor,
    required this.labelColor,
  });

  final List<SpeedSample> samples;
  final double maxVal;
  final Color lineColor;
  final Color gridColor;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    final dashPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;

    // Subtle dashed horizontal ticks only
    for (final frac in [0.0, 0.5, 1.0]) {
      final y = size.height * (1 - frac);
      for (double x = 0; x < size.width; x += 8) {
        canvas.drawLine(Offset(x, y), Offset(math.min(x + 4, size.width), y), dashPaint);
      }
    }

    if (samples.length < 2) {
      return;
    }

    final pts = <Offset>[];
    final count = samples.length;
    for (int i = 0; i < count; i++) {
      final x = (i / (count - 1)) * size.width;
      final norm = (samples[i].mbPerSec / maxVal).clamp(0.0, 1.0);
      final y = size.height - norm * (size.height - 6) - 2;
      pts.add(Offset(x, y));
    }

    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (int i = 1; i < pts.length; i++) {
      final prev = pts[i - 1];
      final curr = pts[i];
      final cx = (prev.dx + curr.dx) / 2;
      path.cubicTo(cx, prev.dy, cx, curr.dy, curr.dx, curr.dy);
    }

    final fillPath = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          lineColor.withValues(alpha: 0.25),
          lineColor.withValues(alpha: 0.01),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawPath(fillPath, fillPaint);

    final strokePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(path, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _ThroughputPainter oldDelegate) => true;
}
