import 'package:material_ui/material_ui.dart';

/// Mandara Corniche design token system for rk_lab_ui.
/// All colors, radii, borders, typography, and motion presets live here.
@immutable
class MandaraTokens extends ThemeExtension<MandaraTokens> {
  const MandaraTokens({
    required this.brightness,
    required this.canvasBase,
    required this.canvasEdge,
    required this.ambientCyan,
    required this.ambientAmber,
    required this.surfacePanel,
    required this.surfaceCard,
    required this.surfaceInput,
    required this.surfaceHover,
    required this.surfaceSelected,
    required this.surfaceGlassBar,
    required this.borderSubtle,
    required this.borderDefault,
    required this.borderFocused,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.textOnAccent,
    required this.accentPrimary,
    required this.accentPrimarySoft,
    required this.accentSecondary,
    required this.accentSecondarySoft,
    required this.accentWarmAction,
    required this.progressBar,
    required this.statusSuccess,
    required this.statusSuccessSoft,
    required this.statusWarning,
    required this.statusWarningSoft,
    required this.statusDanger,
    required this.statusDangerSoft,
    required this.terminalStdout,
    required this.terminalStderr,
    required this.shadowColor,
    required this.radiusPanel,
    required this.radiusCard,
    required this.radiusInput,
    required this.radiusPill,
    required this.rowHeight,
  });

  final Brightness brightness;
  final Color canvasBase;
  final Color canvasEdge;
  final Color ambientCyan;
  final Color ambientAmber;
  final Color surfacePanel;
  final Color surfaceCard;
  final Color surfaceInput;
  final Color surfaceHover;
  final Color surfaceSelected;
  final Color surfaceGlassBar;
  final Color borderSubtle;
  final Color borderDefault;
  final Color borderFocused;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color textOnAccent;
  final Color accentPrimary;
  final Color accentPrimarySoft;
  final Color accentSecondary;
  final Color accentSecondarySoft;
  final Color accentWarmAction;
  final Color progressBar;
  final Color statusSuccess;
  final Color statusSuccessSoft;
  final Color statusWarning;
  final Color statusWarningSoft;
  final Color statusDanger;
  final Color statusDangerSoft;
  final Color terminalStdout;
  final Color terminalStderr;
  final Color shadowColor;

  final double radiusPanel;
  final double radiusCard;
  final double radiusInput;
  final double radiusPill;
  final double rowHeight;

  bool get isDark => brightness == Brightness.dark;

  static const String uiFontFamily = 'Inter';
  static const List<String> uiFontFallback = <String>[
    'Noto Sans SC',
    'Microsoft YaHei UI',
    'Segoe UI',
    'sans-serif',
  ];

  static const String monoFontFamily = 'MapleMono';
  static const List<String> monoFontFallback = <String>[
    'Noto Sans SC',
    'Microsoft YaHei UI',
    'Cascadia Mono',
    'Consolas',
    'monospace',
  ];

  /// Mandara motion presets.
  static const Duration smoothDuration = Duration(milliseconds: 240);
  static const Duration bouncyDuration = Duration(milliseconds: 300);
  static const Curve smoothCurve = Curves.easeOutCubic;
  static const Curve bouncyCurve = Cubic(0.2, 1.08, 0.3, 1.0);

  /// Minimalist Monochrome Dark Mode (secondary toggle).
  static const MandaraTokens dark = MandaraTokens(
    brightness: Brightness.dark,
    canvasBase: Color(0xFF0A0A0B),
    canvasEdge: Color(0xFF0A0A0B),
    ambientCyan: Colors.transparent,
    ambientAmber: Colors.transparent,
    surfacePanel: Color(0xFF121214),
    surfaceCard: Color(0xFF18181B),
    surfaceInput: Color(0xFF0E0E10),
    surfaceHover: Color(0xFF222226),
    surfaceSelected: Color(0xFF27272A),
    surfaceGlassBar: Color(0xFF121214),
    borderSubtle: Color(0xFF202024),
    borderDefault: Color(0xFF2E2E33),
    borderFocused: Color(0xFFF4F4F5),
    textPrimary: Color(0xFFF4F4F5),
    textSecondary: Color(0xFFA1A1AA),
    textMuted: Color(0xFF6B6B74),
    textOnAccent: Color(0xFF0A0A0B),
    accentPrimary: Color(0xFFF4F4F5),
    accentPrimarySoft: Color(0xFF27272A),
    accentSecondary: Color(0xFFD4D4D8),
    accentSecondarySoft: Color(0xFF202024),
    accentWarmAction: Color(0xFFF4F4F5),
    progressBar: Color(0xFF7A99B8),
    statusSuccess: Color(0xFFE4E4E7),
    statusSuccessSoft: Color(0xFF222226),
    statusWarning: Color(0xFFD4D4D8),
    statusWarningSoft: Color(0xFF222226),
    statusDanger: Color(0xFFEF4444),
    statusDangerSoft: Color(0x26EF4444),
    terminalStdout: Color(0xFFE4E4E7),
    terminalStderr: Color(0xFFF87171),
    shadowColor: Color(0x55000000),
    radiusPanel: 10,
    radiusCard: 8,
    radiusInput: 6,
    radiusPill: 999,
    rowHeight: 31,
  );

  /// Minimalist Monochrome Light Mode (default: pure white + crisp black buttons).
  static const MandaraTokens light = MandaraTokens(
    brightness: Brightness.light,
    canvasBase: Color(0xFFF4F4F5),
    canvasEdge: Color(0xFFF4F4F5),
    ambientCyan: Colors.transparent,
    ambientAmber: Colors.transparent,
    surfacePanel: Color(0xFFFFFFFF),
    surfaceCard: Color(0xFFFAFAFA),
    surfaceInput: Color(0xFFF4F4F5),
    surfaceHover: Color(0xFFECECEE),
    surfaceSelected: Color(0xFFE9E9EC),
    surfaceGlassBar: Color(0xFFFFFFFF),
    borderSubtle: Color(0xFFECECEE),
    borderDefault: Color(0xFFDCDCE0),
    borderFocused: Color(0xFF111111),
    textPrimary: Color(0xFF111111),
    textSecondary: Color(0xFF52525B),
    textMuted: Color(0xFF8E8E98),
    textOnAccent: Color(0xFFFFFFFF),
    accentPrimary: Color(0xFF111111),
    accentPrimarySoft: Color(0xFFECECEE),
    accentSecondary: Color(0xFF3F3F46),
    accentSecondarySoft: Color(0xFFF4F4F5),
    accentWarmAction: Color(0xFF111111),
    progressBar: Color(0xFF5B7B9A),
    statusSuccess: Color(0xFF18181B),
    statusSuccessSoft: Color(0xFFECECEE),
    statusWarning: Color(0xFF3F3F46),
    statusWarningSoft: Color(0xFFF4F4F5),
    statusDanger: Color(0xFF991B1B),
    statusDangerSoft: Color(0xFFFEF2F2),
    terminalStdout: Color(0xFF18181B),
    terminalStderr: Color(0xFF991B1B),
    shadowColor: Color(0x14000000),
    radiusPanel: 10,
    radiusCard: 8,
    radiusInput: 6,
    radiusPill: 999,
    rowHeight: 31,
  );

  /// Monospace style with built-in MapleMono and tabular figures.
  TextStyle mono({
    double fontSize = 12,
    FontWeight fontWeight = FontWeight.w400,
    Color? color,
    double? height,
    double? letterSpacing,
  }) {
    return TextStyle(
      fontFamily: monoFontFamily,
      fontFamilyFallback: monoFontFallback,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color ?? textPrimary,
      height: height,
      letterSpacing: letterSpacing,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  /// Primary UI sans-serif style.
  TextStyle ui({
    double fontSize = 12.5,
    FontWeight fontWeight = FontWeight.w400,
    Color? color,
    double? height,
    double? letterSpacing,
    bool tabular = false,
  }) {
    return TextStyle(
      fontFamily: uiFontFamily,
      fontFamilyFallback: uiFontFallback,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color ?? textPrimary,
      height: height,
      letterSpacing: letterSpacing,
      fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
    );
  }

  /// Display heading / key telemetry numeral style.
  TextStyle display({
    double fontSize = 16,
    FontWeight fontWeight = FontWeight.w700,
    Color? color,
    double? letterSpacing,
  }) {
    return TextStyle(
      fontFamily: 'Alexandria',
      fontFamilyFallback: const [
        uiFontFamily,
        'Noto Sans SC',
        'Microsoft YaHei UI',
        'sans-serif',
      ],
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color ?? textPrimary,
      letterSpacing: letterSpacing,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  @override
  MandaraTokens copyWith({
    Brightness? brightness,
    Color? canvasBase,
    Color? canvasEdge,
    Color? ambientCyan,
    Color? ambientAmber,
    Color? surfacePanel,
    Color? surfaceCard,
    Color? surfaceInput,
    Color? surfaceHover,
    Color? surfaceSelected,
    Color? surfaceGlassBar,
    Color? borderSubtle,
    Color? borderDefault,
    Color? borderFocused,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? textOnAccent,
    Color? accentPrimary,
    Color? accentPrimarySoft,
    Color? accentSecondary,
    Color? accentSecondarySoft,
    Color? accentWarmAction,
    Color? progressBar,
    Color? statusSuccess,
    Color? statusSuccessSoft,
    Color? statusWarning,
    Color? statusWarningSoft,
    Color? statusDanger,
    Color? statusDangerSoft,
    Color? terminalStdout,
    Color? terminalStderr,
    Color? shadowColor,
    double? radiusPanel,
    double? radiusCard,
    double? radiusInput,
    double? radiusPill,
    double? rowHeight,
  }) {
    return MandaraTokens(
      brightness: brightness ?? this.brightness,
      canvasBase: canvasBase ?? this.canvasBase,
      canvasEdge: canvasEdge ?? this.canvasEdge,
      ambientCyan: ambientCyan ?? this.ambientCyan,
      ambientAmber: ambientAmber ?? this.ambientAmber,
      surfacePanel: surfacePanel ?? this.surfacePanel,
      surfaceCard: surfaceCard ?? this.surfaceCard,
      surfaceInput: surfaceInput ?? this.surfaceInput,
      surfaceHover: surfaceHover ?? this.surfaceHover,
      surfaceSelected: surfaceSelected ?? this.surfaceSelected,
      surfaceGlassBar: surfaceGlassBar ?? this.surfaceGlassBar,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      borderDefault: borderDefault ?? this.borderDefault,
      borderFocused: borderFocused ?? this.borderFocused,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      textOnAccent: textOnAccent ?? this.textOnAccent,
      accentPrimary: accentPrimary ?? this.accentPrimary,
      accentPrimarySoft: accentPrimarySoft ?? this.accentPrimarySoft,
      accentSecondary: accentSecondary ?? this.accentSecondary,
      accentSecondarySoft: accentSecondarySoft ?? this.accentSecondarySoft,
      accentWarmAction: accentWarmAction ?? this.accentWarmAction,
      progressBar: progressBar ?? this.progressBar,
      statusSuccess: statusSuccess ?? this.statusSuccess,
      statusSuccessSoft: statusSuccessSoft ?? this.statusSuccessSoft,
      statusWarning: statusWarning ?? this.statusWarning,
      statusWarningSoft: statusWarningSoft ?? this.statusWarningSoft,
      statusDanger: statusDanger ?? this.statusDanger,
      statusDangerSoft: statusDangerSoft ?? this.statusDangerSoft,
      terminalStdout: terminalStdout ?? this.terminalStdout,
      terminalStderr: terminalStderr ?? this.terminalStderr,
      shadowColor: shadowColor ?? this.shadowColor,
      radiusPanel: radiusPanel ?? this.radiusPanel,
      radiusCard: radiusCard ?? this.radiusCard,
      radiusInput: radiusInput ?? this.radiusInput,
      radiusPill: radiusPill ?? this.radiusPill,
      rowHeight: rowHeight ?? this.rowHeight,
    );
  }

  @override
  MandaraTokens lerp(ThemeExtension<MandaraTokens>? other, double t) {
    if (other is! MandaraTokens) return this;
    return MandaraTokens(
      brightness: t < 0.5 ? brightness : other.brightness,
      canvasBase: Color.lerp(canvasBase, other.canvasBase, t)!,
      canvasEdge: Color.lerp(canvasEdge, other.canvasEdge, t)!,
      ambientCyan: Color.lerp(ambientCyan, other.ambientCyan, t)!,
      ambientAmber: Color.lerp(ambientAmber, other.ambientAmber, t)!,
      surfacePanel: Color.lerp(surfacePanel, other.surfacePanel, t)!,
      surfaceCard: Color.lerp(surfaceCard, other.surfaceCard, t)!,
      surfaceInput: Color.lerp(surfaceInput, other.surfaceInput, t)!,
      surfaceHover: Color.lerp(surfaceHover, other.surfaceHover, t)!,
      surfaceSelected: Color.lerp(surfaceSelected, other.surfaceSelected, t)!,
      surfaceGlassBar: Color.lerp(surfaceGlassBar, other.surfaceGlassBar, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      borderDefault: Color.lerp(borderDefault, other.borderDefault, t)!,
      borderFocused: Color.lerp(borderFocused, other.borderFocused, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      textOnAccent: Color.lerp(textOnAccent, other.textOnAccent, t)!,
      accentPrimary: Color.lerp(accentPrimary, other.accentPrimary, t)!,
      accentPrimarySoft: Color.lerp(
        accentPrimarySoft,
        other.accentPrimarySoft,
        t,
      )!,
      accentSecondary: Color.lerp(accentSecondary, other.accentSecondary, t)!,
      accentSecondarySoft: Color.lerp(
        accentSecondarySoft,
        other.accentSecondarySoft,
        t,
      )!,
      accentWarmAction: Color.lerp(
        accentWarmAction,
        other.accentWarmAction,
        t,
      )!,
      progressBar: Color.lerp(progressBar, other.progressBar, t)!,
      statusSuccess: Color.lerp(statusSuccess, other.statusSuccess, t)!,
      statusSuccessSoft: Color.lerp(
        statusSuccessSoft,
        other.statusSuccessSoft,
        t,
      )!,
      statusWarning: Color.lerp(statusWarning, other.statusWarning, t)!,
      statusWarningSoft: Color.lerp(
        statusWarningSoft,
        other.statusWarningSoft,
        t,
      )!,
      statusDanger: Color.lerp(statusDanger, other.statusDanger, t)!,
      statusDangerSoft: Color.lerp(
        statusDangerSoft,
        other.statusDangerSoft,
        t,
      )!,
      terminalStdout: Color.lerp(terminalStdout, other.terminalStdout, t)!,
      terminalStderr: Color.lerp(terminalStderr, other.terminalStderr, t)!,
      shadowColor: Color.lerp(shadowColor, other.shadowColor, t)!,
      radiusPanel: radiusPanel,
      radiusCard: radiusCard,
      radiusInput: radiusInput,
      radiusPill: radiusPill,
      rowHeight: rowHeight,
    );
  }
}

extension MandaraContextX on BuildContext {
  MandaraTokens get mandara =>
      Theme.of(this).extension<MandaraTokens>() ?? MandaraTokens.dark;
}

ThemeData buildMandaraTheme(MandaraTokens tokens) {
  final isDark = tokens.isDark;
  final colorScheme = ColorScheme(
    brightness: tokens.brightness,
    primary: tokens.accentPrimary,
    onPrimary: tokens.textOnAccent,
    secondary: tokens.accentSecondary,
    onSecondary: tokens.textOnAccent,
    error: tokens.statusDanger,
    onError: tokens.textOnAccent,
    surface: tokens.surfacePanel,
    onSurface: tokens.textPrimary,
    outline: tokens.borderDefault,
    outlineVariant: tokens.borderSubtle,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: tokens.brightness,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: tokens.canvasBase,
    fontFamily: MandaraTokens.uiFontFamily,
    fontFamilyFallback: MandaraTokens.uiFontFallback,
    extensions: <ThemeExtension<dynamic>>[tokens],
    dividerColor: tokens.borderSubtle,
    splashFactory: NoSplash.splashFactory,
    highlightColor: tokens.surfaceHover.withValues(alpha: 0.45),
    hoverColor: tokens.surfaceHover,
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 350),
      textStyle: tokens.mono(fontSize: 11, color: tokens.textPrimary),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(tokens.radiusInput),
        border: Border.all(color: tokens.borderDefault),
        boxShadow: [
          BoxShadow(
            color: tokens.shadowColor,
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: WidgetStateProperty.all(6),
      radius: const Radius.circular(999),
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.dragged) ||
            states.contains(WidgetState.hovered)) {
          return tokens.accentPrimary.withValues(alpha: 0.55);
        }
        return tokens.textMuted.withValues(alpha: 0.35);
      }),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: tokens.surfaceInput,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      hintStyle: tokens.mono(fontSize: 12, color: tokens.textMuted),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(tokens.radiusInput),
        borderSide: BorderSide(color: tokens.borderDefault),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(tokens.radiusInput),
        borderSide: BorderSide(color: tokens.borderFocused, width: 1.2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(tokens.radiusInput),
        borderSide: BorderSide(color: tokens.statusDanger),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: tokens.surfaceCard,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radiusPanel),
        side: BorderSide(color: tokens.borderDefault),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: tokens.surfaceCard,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      textStyle: tokens.ui(fontSize: 12.5, color: tokens.textPrimary),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radiusCard),
        side: BorderSide(color: tokens.borderDefault),
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      side: BorderSide(color: tokens.borderDefault, width: 1.2),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      fillColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return tokens.accentPrimary;
        return tokens.surfaceInput;
      }),
      checkColor: WidgetStateProperty.all(tokens.textOnAccent),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return tokens.textOnAccent;
        return tokens.textSecondary;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return tokens.accentPrimary;
        return tokens.surfaceInput;
      }),
      trackOutlineColor: WidgetStateProperty.all(tokens.borderDefault),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: tokens.accentPrimary,
      selectionColor: tokens.accentPrimary.withValues(alpha: isDark ? 0.30 : 0.22),
    ),
    textTheme: TextTheme(
      titleMedium: tokens.ui(
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        color: tokens.textPrimary,
      ),
      bodyMedium: tokens.ui(fontSize: 12.5, color: tokens.textPrimary),
      bodySmall: tokens.ui(fontSize: 11.5, color: tokens.textSecondary),
      labelSmall: tokens.ui(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        color: tokens.textSecondary,
        letterSpacing: 0.4,
      ),
    ),
  );
}

/// Clean neutral studio backdrop inspired by Antigravity Light/Dark UI.
class MandaraBackdrop extends StatelessWidget {
  const MandaraBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.mandara;
    return ColoredBox(
      color: t.canvasBase,
      child: child,
    );
  }
}
