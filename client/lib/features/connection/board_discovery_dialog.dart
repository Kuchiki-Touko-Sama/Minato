import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/network/board_discovery.dart';
import '../../core/theme/mandara_theme.dart';
import '../../shared/mandara_widgets.dart';

Future<DiscoveredBoard?> showBoardDiscoveryDialog(
  BuildContext context, {
  required int ctrlPort,
  required int dataPort,
  required List<DiscoveredBoard> initialBoards,
  required ValueChanged<List<DiscoveredBoard>> onBoardsUpdated,
}) {
  return showDialog<DiscoveredBoard>(
    context: context,
    builder: (_) => _BoardDiscoveryDialogBody(
      ctrlPort: ctrlPort,
      dataPort: dataPort,
      initialBoards: initialBoards,
      onBoardsUpdated: onBoardsUpdated,
    ),
  );
}

class _BoardDiscoveryDialogBody extends StatefulWidget {
  const _BoardDiscoveryDialogBody({
    required this.ctrlPort,
    required this.dataPort,
    required this.initialBoards,
    required this.onBoardsUpdated,
  });

  final int ctrlPort;
  final int dataPort;
  final List<DiscoveredBoard> initialBoards;
  final ValueChanged<List<DiscoveredBoard>> onBoardsUpdated;

  @override
  State<_BoardDiscoveryDialogBody> createState() =>
      _BoardDiscoveryDialogBodyState();
}

class _BoardDiscoveryDialogBodyState extends State<_BoardDiscoveryDialogBody> {
  late List<DiscoveredBoard> _boards;
  bool _scanning = false;
  bool _cancelled = false;
  double _progress = 0;
  String _stage = '';

  @override
  void initState() {
    super.initState();
    _boards = List.of(widget.initialBoards);
    unawaited(_startScan());
  }

  @override
  void dispose() {
    _cancelled = true;
    super.dispose();
  }

  Future<void> _startScan() async {
    if (_scanning) return;
    setState(() {
      _scanning = true;
      _cancelled = false;
      _progress = 0.05;
      _stage = '正在探测局域网开发板...';
    });
    final liveMap = <String, DiscoveredBoard>{};
    final result = await BoardDiscovery.scan(
      ctrlPort: widget.ctrlPort,
      dataPort: widget.dataPort,
      isCancelled: () => _cancelled || !mounted,
      onFound: (b) {
        liveMap[b.key] = b;
        if (!mounted) return;
        setState(() {
          _boards = liveMap.values.toList();
        });
      },
      onProgress: (pct, stage) {
        if (!mounted) return;
        setState(() {
          _progress = pct;
          _stage = stage;
        });
      },
    );
    if (!mounted) return;
    setState(() {
      _scanning = false;
      _boards = result;
      _progress = 1.0;
    });
    widget.onBoardsUpdated(result);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    return MandaraDialogShell(
      maxWidth: 520,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.radar_rounded, size: 18, color: t.accentPrimary),
              const SizedBox(width: 8),
              Text(
                '局域网开发板检测',
                style: t.ui(fontSize: 14, fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              MandaraButton(
                label: _scanning ? '扫描中...' : '重新扫描',
                icon: Icons.refresh_rounded,
                compact: true,
                onPressed: _scanning ? null : _startScan,
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(t.radiusPill),
            child: LinearProgressIndicator(
              value: _scanning ? _progress : (_boards.isNotEmpty ? 1.0 : 0.0),
              minHeight: 4,
              backgroundColor: t.surfaceInput,
              valueColor: AlwaysStoppedAnimation<Color>(t.progressBar),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _stage.isEmpty ? '点击设备可直接填充并连接' : _stage,
            style: t.mono(fontSize: 10.5, color: t.textMuted),
          ),
          const SizedBox(height: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 110, maxHeight: 260),
            child: _boards.isEmpty
                ? Center(
                    child: Text(
                      _scanning
                          ? '正在检测 UDP :9002 与局域网 TCP :${widget.ctrlPort}...'
                          : '当前局域网未检测到运行 rk-xferd 的开发板',
                      style: t.ui(fontSize: 12, color: t.textMuted),
                    ),
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: _boards.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (_, i) {
                      final b = _boards[i];
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        decoration: BoxDecoration(
                          color: t.surfaceInput,
                          borderRadius: BorderRadius.circular(t.radiusCard),
                          border: Border.all(color: t.borderDefault),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.developer_board_rounded,
                              size: 18,
                              color: t.textPrimary,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        '${b.host}:${b.ctrlPort}',
                                        style: t.mono(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      StatusPill(
                                        label: b.arch,
                                        foreground: t.textSecondary,
                                        fontSize: 9.5,
                                      ),
                                      if (b.sim) ...[
                                        const SizedBox(width: 4),
                                        StatusPill(
                                          label: 'SIM',
                                          foreground: t.textOnAccent,
                                          background: t.accentPrimary,
                                          borderColor: t.accentPrimary,
                                          fontSize: 9.5,
                                        ),
                                      ],
                                      if (b.authRequired) ...[
                                        const SizedBox(width: 4),
                                        StatusPill(
                                          label: '需口令',
                                          mono: false,
                                          foreground: t.textSecondary,
                                          fontSize: 9.5,
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${b.hostname} · ${b.rttMs} ms · ${b.via.toUpperCase()}',
                                    style: t.mono(fontSize: 10.5, color: t.textMuted),
                                  ),
                                ],
                              ),
                            ),
                            MandaraButton(
                              label: '连接',
                              tone: MandaraButtonTone.primary,
                              filled: true,
                              compact: true,
                              onPressed: () => Navigator.of(context).pop(b),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              MandaraButton(
                label: '关闭',
                onPressed: () => Navigator.of(context).pop(null),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
