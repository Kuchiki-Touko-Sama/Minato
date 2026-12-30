import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rk_lab_ui/core/network/control_client.dart';
import 'package:rk_lab_ui/core/protocol/models.dart';
import 'package:rk_lab_ui/core/theme/mandara_theme.dart';
import 'package:rk_lab_ui/features/browser/browser_controller.dart';
import 'package:rk_lab_ui/features/queue/transfer_controller.dart';
import 'package:rk_lab_ui/features/queue/transfer_queue_tab.dart';
import 'package:rk_lab_ui/features/verify/verify_controller.dart';
import 'package:rk_lab_ui/features/verify/verify_tab.dart';
import 'package:rk_lab_ui/main.dart';
import 'package:rk_lab_ui/shared/mandara_widgets.dart';
import 'package:rk_lab_ui/shared/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Monochrome workbench renders cleanly at 1440x900 and min 1024x640', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = await SettingsStore.create();

    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(RkLabApp(settings: settings, autoDiscoverOnStart: false));
    await tester.pump(const Duration(milliseconds: 300));

    // Top bar brand & in-app frameless window controls
    expect(find.text('Minato'), findsOneWidget);
    expect(find.text('连接'), findsOneWidget);
    expect(find.byIcon(Icons.radar_rounded), findsOneWidget);
    expect(find.byTooltip('最小化'), findsOneWidget);
    expect(find.byTooltip('最大化'), findsOneWidget);
    expect(find.byTooltip('关闭'), findsOneWidget);

    // Click logo to open About Minato dialog and close cleanly.
    await tester.tap(find.byTooltip('关于 Minato'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('https://github.com/Kuchiki-Touko-Sama/Minato'), findsOneWidget);
    expect(find.textContaining('河北大学'), findsWidgets);
    await tester.tap(find.text('关闭').last);
    await tester.pump(const Duration(milliseconds: 300));

    // Settings dialog switches update visually right away without closing dialog.
    await tester.tap(find.byTooltip('连接与偏好设置'));
    await tester.pump(const Duration(milliseconds: 300));
    final autoSwitchFinder = find.widgetWithText(SwitchListTile, '断线后自动重连（每 3 秒）');
    final motionSwitchFinder = find.widgetWithText(SwitchListTile, '减少动态效果（跳过弹性与过渡）');
    expect(tester.widget<SwitchListTile>(autoSwitchFinder).value, isFalse);
    expect(tester.widget<SwitchListTile>(motionSwitchFinder).value, isFalse);
    await tester.tap(autoSwitchFinder);
    await tester.tap(motionSwitchFinder);
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.widget<SwitchListTile>(autoSwitchFinder).value, isTrue);
    expect(tester.widget<SwitchListTile>(motionSwitchFinder).value, isTrue);
    await tester.tap(find.text('完成'));
    await tester.pump(const Duration(milliseconds: 300));

    // Dual-pane browser titles
    expect(find.text('PC 本地'), findsOneWidget);
    expect(find.text('目标开发板'), findsOneWidget);
    expect(find.byTooltip('删除选中文件/目录'), findsOneWidget);

    // Close button stays pinned near right edge at 1440px and maximized 2560px.
    final closeRight1440 = tester.getTopRight(find.byTooltip('关闭')).dx;
    expect(1440 - closeRight1440, lessThan(24));
    await tester.binding.setSurfaceSize(const Size(2560, 1440));
    await tester.pump(const Duration(milliseconds: 100));
    final closeRight2560 = tester.getTopRight(find.byTooltip('关闭')).dx;
    expect(2560 - closeRight2560, lessThan(24));
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    await tester.pump(const Duration(milliseconds: 100));

    // Bottom 5 tabs at 1440x900
    for (final label in ['传输队列', '校验台', '运行输出', '进程与端口', '模块管理']) {
      expect(find.text(label), findsOneWidget);
      await tester.tap(find.text(label));
      await tester.pump(const Duration(milliseconds: 150));
    }

    // Theme toggle Light (default) -> Dark -> Light
    await tester.tap(find.byTooltip('切换至深色模式'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.byTooltip('切换至浅色模式'), findsOneWidget);
    await tester.tap(find.byTooltip('切换至浅色模式'));
    await tester.pump(const Duration(milliseconds: 150));

    // Also verify minimum window size 1024x640 produces zero overflow
    await tester.binding.setSurfaceSize(const Size(1024, 640));
    await tester.pump(const Duration(milliseconds: 150));
    for (final label in ['传输队列', '校验台', '运行输出', '进程与端口', '模块管理']) {
      await tester.tap(find.text(label));
      await tester.pump(const Duration(milliseconds: 120));
    }

    expect(tester.takeException(), isNull);
  });

  testWidgets('VerifyTab renders full SHA-256 record without overflow in tight height', (tester) async {
    final client = ControlClient();
    final vc = VerifyController(client);
    vc.addRecord(VerifyRecord(
      id: 'v1',
      timestamp: DateTime(2026, 12, 29, 10, 28, 51),
      localName: 'README.md',
      localPath: r'D:\README.md',
      remoteName: 'README.md',
      remotePath: '/userdata/README.md',
      algo: 'sha256',
      size: 648,
      localHash: 'fefd7e72c8b2c0d2cecece34702b12d3220d8e8a47c18a6c91b4e1192f64d0aa',
      remoteHash: 'fefd7e72c8b2c0d2cecece34702b12d3220d8e8a47c18a6c91b4e1192f64d0aa',
      localElapsedMs: 1,
      remoteElapsedMs: 1,
      localRateMbS: 0.42,
      remoteRateMbS: 0.42,
      sourceLabel: '对比校验',
    ));

    await tester.pumpWidget(MaterialApp(
      theme: buildMandaraTheme(MandaraTokens.light),
      home: Scaffold(
        body: SizedBox(
          width: 980,
          height: 200,
          child: VerifyTab(
            controller: vc,
            canCompare: true,
            onCompare: () {},
            onCopyToast: (_) {},
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(find.text('HASH MATCH'), findsOneWidget);
    expect(tester.takeException(), isNull);
    vc.dispose();
    await client.dispose();
  });

  testWidgets('Upload options dialog with CheckboxListTile throws no Material warning', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildMandaraTheme(MandaraTokens.light),
      home: Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => showUploadOptionsDialog(
              ctx,
              fileName: 'demo_arm64',
              targetRemotePath: '/userdata/demo_arm64',
              elf: const ElfCheckResult(
                isElf: true,
                elfClass: '64-bit',
                endian: 'little',
                machineHex: '0x00B7',
                machineName: 'aarch64',
                compat: ElfCompat.ok,
              ),
              defaultAlgo: 'sha256',
            ),
            child: const Text('OPEN'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();
    expect(find.text('开始上传'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('showInputDialog closes cleanly without _dependents.isEmpty assertion', (tester) async {
    String? result;
    await tester.pumpWidget(MaterialApp(
      theme: buildMandaraTheme(MandaraTokens.light),
      home: Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(
            onPressed: () async {
              result = await showInputDialog(
                ctx,
                title: '新建远端目录',
                hint: '输入目录名称',
              );
            },
            child: const Text('INPUT'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('INPUT'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'lab_demo');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(result, 'lab_demo');
    expect(tester.takeException(), isNull);
  });

  test('BrowserController remote bookmarks keep root first and support add/remove', () async {
    final client = ControlClient();
    List<String>? persisted;
    final bc = BrowserController(
      client,
      onBookmarksChanged: (list) => persisted = list,
    );
    expect(bc.remoteBookmarks, ['/', '/root']);
    bc.addRemoteBookmark('/opt/lab');
    expect(bc.remoteBookmarks.contains('/opt/lab'), isTrue);
    expect(persisted?.contains('/opt/lab'), isTrue);
    bc.removeRemoteBookmark('/root');
    expect(bc.remoteBookmarks.contains('/root'), isFalse);
    bc.removeRemoteBookmark('/');
    expect(bc.remoteBookmarks.first, '/');
    bc.dispose();
    await client.dispose();
  });

  testWidgets('TransferQueueTab initializes 60s baseline samples cleanly', (tester) async {
    final client = ControlClient();
    final tc = TransferController(
      client: client,
      onRemoteMutated: () {},
      onLocalMutated: () {},
      onVerifyRecord: (_) {},
      onAutoRunTrigger: (_, _) async {},
      onNotice: (_) {},
    );
    expect(tc.speedSamples.length, 60);
    await tester.pumpWidget(MaterialApp(
      theme: buildMandaraTheme(MandaraTokens.light),
      home: Scaffold(
        body: SizedBox(
          width: 1000,
          height: 220,
          child: TransferQueueTab(controller: tc, reduceMotion: true),
        ),
      ),
    ));
    await tester.pump();
    expect(find.text('吞吐速率（最近 60s）'), findsOneWidget);
    expect(tester.takeException(), isNull);
    tc.dispose();
    await client.dispose();
  });
}
