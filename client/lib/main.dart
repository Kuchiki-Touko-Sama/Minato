import 'package:material_ui/material_ui.dart';

import 'core/theme/mandara_theme.dart';
import 'shared/settings_store.dart';
import 'workbench_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = await SettingsStore.create();
  runApp(RkLabApp(settings: settings));
}

class RkLabApp extends StatefulWidget {
  const RkLabApp({
    super.key,
    required this.settings,
    this.autoDiscoverOnStart = true,
  });

  final SettingsStore settings;
  final bool autoDiscoverOnStart;

  @override
  State<RkLabApp> createState() => _RkLabAppState();
}

class _RkLabAppState extends State<RkLabApp> {
  late bool _isDarkMode;
  late bool _reduceMotion;

  @override
  void initState() {
    super.initState();
    _isDarkMode = widget.settings.isDarkMode;
    _reduceMotion = widget.settings.reduceMotion;
  }

  void _toggleTheme() {
    setState(() => _isDarkMode = !_isDarkMode);
    widget.settings.setDarkMode(_isDarkMode);
  }

  void _toggleReduceMotion() {
    setState(() => _reduceMotion = !_reduceMotion);
    widget.settings.setReduceMotion(_reduceMotion);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Minato · RK3588 双栏快传与实验控制工作台',
      debugShowCheckedModeBanner: false,
      theme: buildMandaraTheme(MandaraTokens.light),
      darkTheme: buildMandaraTheme(MandaraTokens.dark),
      themeMode: _isDarkMode ? ThemeMode.dark : ThemeMode.light,
      home: WorkbenchPage(
        settings: widget.settings,
        isDarkMode: _isDarkMode,
        reduceMotion: _reduceMotion,
        onToggleTheme: _toggleTheme,
        onToggleReduceMotion: _toggleReduceMotion,
        autoDiscoverOnStart: widget.autoDiscoverOnStart,
      ),
    );
  }
}
