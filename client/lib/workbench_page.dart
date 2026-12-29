import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/network/board_discovery.dart';
import '../../core/network/control_client.dart';
import '../../core/platform/window_controls.dart';
import '../../core/protocol/models.dart';
import '../../core/theme/mandara_theme.dart';
import '../../shared/formatters.dart';
import '../../shared/mandara_widgets.dart';
import '../../shared/settings_store.dart';
import 'features/browser/browser_controller.dart';
import 'features/browser/dual_pane_browser.dart';
import 'features/connection/board_discovery_dialog.dart';
import 'features/connection/top_status_bar.dart';
import 'features/kmod/kmod_controller.dart';
import 'features/kmod/kmod_tab.dart';
import 'features/procmon/procmon_controller.dart';
import 'features/procmon/procmon_tab.dart';
import 'features/queue/transfer_controller.dart';
import 'features/queue/transfer_queue_tab.dart';
import 'features/runner/run_output_tab.dart';
import 'features/runner/runner_controller.dart';
import 'features/verify/verify_controller.dart';
import 'features/verify/verify_tab.dart';

class WorkbenchPage extends StatefulWidget {
  const WorkbenchPage({
    super.key,
    required this.settings,
    required this.isDarkMode,
    required this.reduceMotion,
    required this.onToggleTheme,
    required this.onToggleReduceMotion,
    this.autoDiscoverOnStart = true,
  });

  final SettingsStore settings;
  final bool isDarkMode;
  final bool reduceMotion;
  final VoidCallback onToggleTheme;
  final VoidCallback onToggleReduceMotion;
  final bool autoDiscoverOnStart;

  @override
  State<WorkbenchPage> createState() => _WorkbenchPageState();
}

class _WorkbenchPageState extends State<WorkbenchPage> {
  late final ControlClient _client;
  late final BrowserController _browser;
  late final TransferController _transfer;
  late final VerifyController _verify;
  late final RunnerController _runner;
  late final ProcmonController _procmon;
  late final KmodController _kmod;

  late final TextEditingController _hostCtrl;
  late final TextEditingController _ctrlPortCtrl;
  late final TextEditingController _dataPortCtrl;
  late final TextEditingController _tokenCtrl;

  final List<StreamSubscription<dynamic>> _subs = [];

  LinkState _linkState = LinkState.disconnected;
  HandshakeInfo? _handshake;
  int? _rttMs;
  TelemetrySnapshot? _telemetry;
  bool _autoReconnect = false;
  List<DiscoveredBoard> _discoveredBoards = const [];
  bool _scanningBoards = false;

  int _activeTab = 0;
  bool _panelExpanded = true;
  double _bottomHeight = 278;

  String? _toastText;
  Timer? _toastTimer;

  static const _tabs = [
    (Icons.swap_horiz_rounded, '传输队列'),
    (Icons.verified_outlined, '校验台'),
    (Icons.terminal_rounded, '运行输出'),
    (Icons.hub_outlined, '进程与端口'),
    (Icons.extension_outlined, '模块管理'),
  ];

  @override
  void initState() {
    super.initState();
    unawaited(WindowControls.init());
    final saved = widget.settings.loadConnection();
    _autoReconnect = widget.settings.autoReconnect;

    _hostCtrl = TextEditingController(text: saved.host);
    _ctrlPortCtrl = TextEditingController(text: saved.ctrlPort.toString());
    _dataPortCtrl = TextEditingController(text: saved.dataPort.toString());
    _tokenCtrl = TextEditingController(text: saved.token);

    _client = ControlClient()..autoReconnect = _autoReconnect;
    _browser = BrowserController(
      _client,
      initialBookmarks: widget.settings.loadRemoteBookmarks(),
      onBookmarksChanged: (list) => unawaited(widget.settings.saveRemoteBookmarks(list)),
    );
    _verify = VerifyController(_client)..setAlgo(widget.settings.hashAlgo);
    _runner = RunnerController(_client);
    _procmon = ProcmonController(_client);
    _kmod = KmodController(_client);
    _transfer = TransferController(
      client: _client,
      onRemoteMutated: () => _browser.refreshRemote(),
      onLocalMutated: () => _browser.refreshLocal(),
      onVerifyRecord: (r) => _verify.addRecord(r),
      onAutoRunTrigger: (remotePath, args) async {
        setState(() {
          _activeTab = 2;
          _panelExpanded = true;
        });
        await _startRemoteProgram(remotePath, args);
      },
      onNotice: _showToast,
    );

    _subs.add(_client.onStateChanged.listen((s) {
      if (!mounted) return;
      setState(() => _linkState = s);
      if (s == LinkState.disconnected) {
        _handshake = null;
        _telemetry = null;
        _browser.onDisconnected();
        _transfer.cancelAllOnDisconnect();
        _runner.onDisconnected();
        _procmon.clear();
        _kmod.clear();
      }
    }));
    _subs.add(_client.onRttChanged.listen((rtt) {
      if (!mounted) return;
      setState(() => _rttMs = rtt);
    }));
    _subs.add(_client.onTelemetry.listen((snap) {
      if (!mounted) return;
      setState(() => _telemetry = snap);
    }));
    _subs.add(_client.onNotice.listen(_showToast));

    unawaited(_browser.refreshLocal());
    if (widget.autoDiscoverOnStart) {
      unawaited(_scanLanBoardsSilent());
    }
  }

  Future<void> _scanLanBoardsSilent() async {
    if (_scanningBoards || !mounted) return;
    setState(() => _scanningBoards = true);
    try {
      final ctrlPort = int.tryParse(_ctrlPortCtrl.text.trim()) ?? 9000;
      final dataPort = int.tryParse(_dataPortCtrl.text.trim()) ?? 9001;
      final boards = await BoardDiscovery.scan(
        ctrlPort: ctrlPort,
        dataPort: dataPort,
        isCancelled: () => !mounted,
      );
      if (!mounted) return;
      setState(() {
        _discoveredBoards = boards;
        _scanningBoards = false;
      });
    } catch (_) {
      if (mounted) setState(() => _scanningBoards = false);
    }
  }

  Future<void> _openBoardDiscovery() async {
    final ctrlPort = int.tryParse(_ctrlPortCtrl.text.trim()) ?? 9000;
    final dataPort = int.tryParse(_dataPortCtrl.text.trim()) ?? 9001;
    final chosen = await showBoardDiscoveryDialog(
      context,
      ctrlPort: ctrlPort,
      dataPort: dataPort,
      initialBoards: _discoveredBoards,
      onBoardsUpdated: (list) {
        if (mounted) setState(() => _discoveredBoards = list);
      },
    );
    if (chosen != null && mounted) {
      await _quickConnectBoard(chosen);
    }
  }

  Future<void> _quickConnectBoard(DiscoveredBoard board) async {
    _hostCtrl.text = board.host;
    _ctrlPortCtrl.text = board.ctrlPort.toString();
    _dataPortCtrl.text = board.dataPort.toString();
    if (_client.isConnected) {
      await _client.disconnect();
    }
    await _onConnectToggle();
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _hostCtrl.dispose();
    _ctrlPortCtrl.dispose();
    _dataPortCtrl.dispose();
    _tokenCtrl.dispose();
    _browser.dispose();
    _transfer.dispose();
    _verify.dispose();
    _runner.dispose();
    _procmon.dispose();
    _kmod.dispose();
    unawaited(_client.dispose());
    super.dispose();
  }

  bool get _effectiveReduceMotion =>
      widget.reduceMotion || MediaQuery.disableAnimationsOf(context);

  void _showToast(String message) {
    if (!mounted) return;
    _toastTimer?.cancel();
    setState(() => _toastText = message);
    _toastTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _toastText = null);
    });
  }

  Future<void> _onConnectToggle() async {
    if (_client.isConnected) {
      await _client.disconnect();
      _showToast('已断开连接');
      return;
    }
    final cfg = ConnectionConfig(
      host: _hostCtrl.text.trim().isEmpty ? '127.0.0.1' : _hostCtrl.text.trim(),
      ctrlPort: int.tryParse(_ctrlPortCtrl.text.trim()) ?? 9000,
      dataPort: int.tryParse(_dataPortCtrl.text.trim()) ?? 9001,
      token: _tokenCtrl.text,
    );
    await widget.settings.saveConnection(cfg);
    try {
      final info = await _client.connect(cfg);
      if (!mounted) return;
      setState(() => _handshake = info);
      _browser.onConnected(info);
      unawaited(_refreshTelemetry());
      unawaited(_procmon.refresh());
      unawaited(_kmod.refresh());
      unawaited(_kmod.fetchDmesg());
      _showToast('已连接 ${info.hostname} (${info.arch}${info.sim ? " · SIM" : ""})');
    } catch (e) {
      _showToast(e is AgentException ? '连接失败：${e.message}' : '连接失败：$e');
    }
  }

  Future<void> _refreshTelemetry() async {
    if (!_client.isConnected) return;
    try {
      final snap = await _client.getTelemetry();
      if (mounted) setState(() => _telemetry = snap);
    } catch (e) {
      _showToast('刷新遥测失败: $e');
    }
  }

  Future<void> _handleUploadFile(LocalFileItem item) async {
    if (!_client.isConnected) return;
    final elf = await _transfer.inspectLocalElf(item.fullPath);
    if (!mounted) return;

    if (elf.isElf && elf.compat == ElfCompat.mismatch) {
      final proceed = await showElfMismatchDialog(
        context,
        fileName: item.name,
        elf: elf,
        blockRunMode: false,
      );
      if (proceed != true) return;
    } else if (elf.isElf && elf.compat == ElfCompat.warn) {
      final proceed = await showElfMismatchDialog(
        context,
        fileName: item.name,
        elf: elf,
        blockRunMode: false,
      );
      if (proceed != true) return;
    }
    if (!mounted) return;

    final remoteTarget = posixJoin(_browser.remotePath, item.name);
    final opts = await showUploadOptionsDialog(
      context,
      fileName: item.name,
      targetRemotePath: remoteTarget,
      elf: elf,
      defaultAlgo: _verify.algo,
    );
    if (opts == null) return;

    _verify.setAlgo(opts.algo);
    unawaited(widget.settings.setHashAlgo(opts.algo));
    setState(() {
      _activeTab = 0;
      _panelExpanded = true;
    });
    await _transfer.enqueueUpload(
      localPath: item.fullPath,
      remotePath: remoteTarget,
      algo: opts.algo,
      overwrite: opts.overwrite,
      ensureExec: opts.ensureExec,
      autoRun: opts.autoRun,
      runArgs: opts.runArgs,
      elf: elf,
    );
  }

  Future<void> _handleDroppedPaths(List<String> rawPaths) async {
    if (!_client.isConnected) {
      _showToast('请先连接 RK3588 开发板后再拖拽上传');
      return;
    }
    final files = await expandDroppedPaths(rawPaths);
    if (files.isEmpty) return;

    for (final fp in files) {
      final name = p.basename(fp);
      final elf = await _transfer.inspectLocalElf(fp);
      if (!mounted) return;
      if (elf.isElf && (elf.compat == ElfCompat.mismatch || elf.compat == ElfCompat.warn)) {
        final ok = await showElfMismatchDialog(
          context,
          fileName: name,
          elf: elf,
          blockRunMode: false,
        );
        if (ok != true) continue;
      }
      final remoteTarget = posixJoin(_browser.remotePath, name);
      await _transfer.enqueueUpload(
        localPath: fp,
        remotePath: remoteTarget,
        algo: _verify.algo,
        ensureExec: elf.isElf && elf.compat == ElfCompat.ok,
        elf: elf,
      );
    }
    if (mounted) {
      setState(() {
        _activeTab = 0;
        _panelExpanded = true;
      });
    }
  }

  void _handleDownloadFile(RemoteFileItem item) {
    if (!_client.isConnected) return;
    final remotePath = posixJoin(_browser.remotePath, item.name);
    final localTarget = p.join(_browser.localPath, item.name);
    setState(() {
      _activeTab = 0;
      _panelExpanded = true;
    });
    _transfer.enqueueDownload(
      remotePath: remotePath,
      localPath: localTarget,
      totalSize: item.size,
      mtime: item.mtime.millisecondsSinceEpoch ~/ 1000,
      algo: _verify.algo,
    );
  }

  void _handleCompareVerify() {
    final l = _browser.selectedLocal;
    final r = _browser.selectedRemote;
    if (l == null || r == null || l.isDir || r.isDir) return;
    setState(() {
      _activeTab = 1;
      _panelExpanded = true;
    });
    unawaited(_verify.compareFiles(
      localPath: l.fullPath,
      localName: l.name,
      remotePath: posixJoin(_browser.remotePath, r.name),
      remoteName: r.name,
    ));
  }

  Future<void> _handleRunRemote(RemoteFileItem item) async {
    final remotePath = posixJoin(_browser.remotePath, item.name);
    try {
      final elf = await _client.inspectElf(remotePath);
      if (!mounted) return;
      if (elf.isElf && elf.compat == ElfCompat.mismatch) {
        await showElfMismatchDialog(
          context,
          fileName: item.name,
          elf: elf,
          blockRunMode: true,
        );
        return;
      }
      final args = await showInputDialog(
        context,
        title: '运行远端程序：${item.name}',
        hint: '命令行参数（可选，按空格分词，不经 Shell 拼接）',
        initialValue: _runner.argsText,
        confirmLabel: '立即运行',
      );
      if (!mounted) return;
      setState(() {
        _activeTab = 2;
        _panelExpanded = true;
      });
      await _startRemoteProgram(remotePath, args ?? '');
    } catch (e) {
      _showToast(e is AgentException ? e.message : '运行检查失败: $e');
    }
  }

  Future<void> _startRemoteProgram(String remotePath, String args) async {
    if (_runner.running) {
      final stopFirst = await showConfirmDialog(
        context,
        title: '已有托管程序运行中',
        message: '当前 PID ${_runner.pid} 仍在运行。是否先停止旧任务再启动新程序？',
        confirmLabel: '停止并启动',
        tone: MandaraButtonTone.amber,
      );
      if (!stopFirst) return;
      final ok = await _runner.stop(force: false);
      if (!ok) {
        await _runner.stop(force: true);
      }
    }
    try {
      await _runner.start(remotePath: remotePath, args: args, ensureExec: true);
    } catch (e) {
      _showToast(e is AgentException ? e.message : '启动失败: $e');
    }
  }

  Future<void> _handleChmodExec(RemoteFileItem item) async {
    try {
      await _client.chmodExec(posixJoin(_browser.remotePath, item.name));
      await _browser.refreshRemote();
      _showToast('已赋予可执行权限: ${item.name}');
    } catch (e) {
      _showToast(e is AgentException ? e.message : '设置权限失败: $e');
    }
  }

  void _handleLoadKernelModule(String remoteKoPath) {
    _kmod.setPendingKoPath(remoteKoPath);
    setState(() {
      _activeTab = 4;
      _panelExpanded = true;
    });
    _showToast('已填入模块路径：$remoteKoPath，确认参数后点击「加载模块」');
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    final reduce = _effectiveReduceMotion;
    final connected = _linkState == LinkState.connected;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: MandaraBackdrop(
        child: SafeArea(
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.all(10),
                child: Stack(
                  children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. Top glass connection + telemetry bar
                    ListenableBuilder(
                      listenable: Listenable.merge([_hostCtrl, _ctrlPortCtrl]),
                      builder: (_, _) => TopStatusBar(
                        hostCtrl: _hostCtrl,
                        ctrlPortCtrl: _ctrlPortCtrl,
                        dataPortCtrl: _dataPortCtrl,
                        tokenCtrl: _tokenCtrl,
                        linkState: _linkState,
                        handshake: _handshake,
                        rttMs: _rttMs,
                        telemetry: _telemetry,
                        autoReconnect: _autoReconnect,
                        isDarkMode: widget.isDarkMode,
                        reduceMotion: reduce,
                        discoveredBoards: _discoveredBoards,
                        scanningBoards: _scanningBoards,
                        onConnectToggle: _onConnectToggle,
                        onOpenDiscovery: _openBoardDiscovery,
                        onQuickConnectBoard: _quickConnectBoard,
                        onRefreshTelemetry: _refreshTelemetry,
                        onToggleAutoReconnect: (v) {
                          setState(() => _autoReconnect = v);
                          _client.autoReconnect = v;
                          unawaited(widget.settings.setAutoReconnect(v));
                        },
                        onToggleTheme: widget.onToggleTheme,
                        onToggleReduceMotion: widget.onToggleReduceMotion,
                        onCopyToast: _showToast,
                      ),
                    ),
                    const SizedBox(height: 10),

                    // 2. Main dual-pane file browser workspace
                    Expanded(
                      child: ListenableBuilder(
                        listenable: _browser,
                        builder: (_, _) => DualPaneBrowser(
                          controller: _browser,
                          connected: connected,
                          reduceMotion: reduce,
                          onUploadFile: _handleUploadFile,
                          onUploadDroppedPaths: _handleDroppedPaths,
                          onDownloadFile: _handleDownloadFile,
                          onCompareVerify: _handleCompareVerify,
                          onRunRemote: _handleRunRemote,
                          onLoadKernelModule: _handleLoadKernelModule,
                          onChmodExec: _handleChmodExec,
                          onError: _showToast,
                        ),
                      ),
                    ),

                    // Horizontal resize handle for bottom dock
                    if (_panelExpanded)
                      MouseRegion(
                        cursor: SystemMouseCursors.resizeRow,
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onVerticalDragUpdate: (d) {
                            setState(() {
                              _bottomHeight = (_bottomHeight - d.delta.dy).clamp(170.0, 440.0);
                            });
                          },
                          child: const SizedBox(
                            height: 10,
                            child: Center(
                              child: SizedBox(width: 44, height: 3),
                            ),
                          ),
                        ),
                      )
                    else
                      const SizedBox(height: 10),

                    // 3. Collapsible 5-Tab Control Dock
                    AnimatedContainer(
                      duration: reduce ? Duration.zero : MandaraTokens.smoothDuration,
                      curve: MandaraTokens.smoothCurve,
                      height: _panelExpanded ? _bottomHeight : 44,
                      child: GlassPanel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Segmented pill Tab Bar
                            Container(
                              height: 42,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                border: _panelExpanded
                                    ? Border(bottom: BorderSide(color: t.borderSubtle))
                                    : null,
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: BoxDecoration(
                                      color: t.surfaceInput,
                                      borderRadius: BorderRadius.circular(t.radiusPill),
                                      border: Border.all(color: t.borderSubtle),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        for (int i = 0; i < _tabs.length; i++)
                                          _SegmentedTabPill(
                                            icon: _tabs[i].$1,
                                            label: _tabs[i].$2,
                                            active: _activeTab == i,
                                            reduceMotion: reduce,
                                            badge: _badgeForTab(i),
                                            onTap: () {
                                              setState(() {
                                                _activeTab = i;
                                                if (!_panelExpanded) _panelExpanded = true;
                                              });
                                              if (i == 3 && connected) unawaited(_procmon.refresh());
                                              if (i == 4 && connected) {
                                                unawaited(_kmod.refresh());
                                                if (_kmod.dmesgLines.isEmpty) {
                                                  unawaited(_kmod.fetchDmesg());
                                                }
                                              }
                                            },
                                          ),
                                      ],
                                    ),
                                  ),
                                  const Spacer(),
                                  IconButton(
                                    icon: Icon(
                                      _panelExpanded
                                          ? Icons.keyboard_arrow_down_rounded
                                          : Icons.keyboard_arrow_up_rounded,
                                      size: 18,
                                    ),
                                    color: t.textSecondary,
                                    tooltip: _panelExpanded ? '折叠底部面板' : '展开底部面板',
                                    onPressed: () =>
                                        setState(() => _panelExpanded = !_panelExpanded),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                ],
                              ),
                            ),
                            if (_panelExpanded)
                              Expanded(
                                child: IndexedStack(
                                  index: _activeTab,
                                  children: [
                                    ListenableBuilder(
                                      listenable: _transfer,
                                      builder: (_, _) => TransferQueueTab(
                                        controller: _transfer,
                                        reduceMotion: reduce,
                                      ),
                                    ),
                                    ListenableBuilder(
                                      listenable: Listenable.merge([_verify, _browser]),
                                      builder: (_, _) => VerifyTab(
                                        controller: _verify,
                                        canCompare: connected &&
                                            _browser.selectedLocal != null &&
                                            !_browser.selectedLocal!.isDir &&
                                            _browser.selectedRemote != null &&
                                            !_browser.selectedRemote!.isDir,
                                        onCompare: _handleCompareVerify,
                                        onCopyToast: _showToast,
                                      ),
                                    ),
                                    ListenableBuilder(
                                      listenable: _runner,
                                      builder: (_, _) => RunOutputTab(
                                        controller: _runner,
                                        connected: connected,
                                        onRunRequest: _startRemoteProgram,
                                        onNotice: _showToast,
                                      ),
                                    ),
                                    ListenableBuilder(
                                      listenable: _procmon,
                                      builder: (_, _) => ProcmonTab(
                                        controller: _procmon,
                                        connected: connected,
                                        onNotice: _showToast,
                                      ),
                                    ),
                                    ListenableBuilder(
                                      listenable: _kmod,
                                      builder: (_, _) => KmodTab(
                                        controller: _kmod,
                                        connected: connected,
                                        onNotice: _showToast,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                // Non-intrusive toast pill
                if (_toastText != null)
                  Positioned(
                    right: 16,
                    bottom: (_panelExpanded ? _bottomHeight : 44) + 18,
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: t.surfaceCard,
                          borderRadius: BorderRadius.circular(t.radiusPill),
                          border: Border.all(color: t.accentPrimary.withValues(alpha: 0.45)),
                          boxShadow: [
                            BoxShadow(
                              color: t.shadowColor,
                              blurRadius: 18,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Text(
                          _toastText!,
                          style: t.ui(fontSize: 12, fontWeight: FontWeight.w500),
                        ),
                      ),
                    ),
                  ),
                  ],
                ),
              ),
              // Invisible drag strip along the 10px top outer padding above the bar.
              const Positioned(
                top: 4,
                left: 0,
                right: 0,
                height: 10,
                child: WindowDragArea(),
              ),
              Positioned(
                top: 0,
                left: 8,
                right: 8,
                height: 4,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeUpDown,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onPanStart: (_) => WindowControls.startResizeTop(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _badgeForTab(int i) {
    if (i == 0 && _transfer.activeCount > 0) return '${_transfer.activeCount}';
    if (i == 2 && _runner.running) return 'RUN';
    return null;
  }
}

class _SegmentedTabPill extends StatelessWidget {
  const _SegmentedTabPill({
    required this.icon,
    required this.label,
    required this.active,
    required this.reduceMotion,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final String label;
  final bool active;
  final bool reduceMotion;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    return InkWell(
      onTap: onTap,
      hoverColor: active ? t.textOnAccent.withValues(alpha: 0.14) : t.surfaceHover,
      highlightColor: active
          ? t.textOnAccent.withValues(alpha: 0.2)
          : t.surfaceHover.withValues(alpha: 0.7),
      borderRadius: BorderRadius.circular(t.radiusPill),
      child: AnimatedContainer(
        duration: reduceMotion ? Duration.zero : MandaraTokens.bouncyDuration,
        curve: MandaraTokens.bouncyCurve,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: active ? t.accentPrimary : Colors.transparent,
          borderRadius: BorderRadius.circular(t.radiusPill),
          border: Border.all(
            color: active ? t.accentPrimary : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13.5,
              color: active ? t.textOnAccent : t.textSecondary,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: t.ui(
                fontSize: 11.5,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: active ? t.textOnAccent : t.textSecondary,
              ),
            ),
            if (badge != null) ...[
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: active ? t.textOnAccent : t.accentPrimary,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  badge!,
                  style: t.mono(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    color: active ? t.accentPrimary : t.textOnAccent,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
