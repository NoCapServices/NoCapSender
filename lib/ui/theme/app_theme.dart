import 'package:material_ui/material_ui.dart';

/// Semantic color tokens for NoCapSender supporting Light and Dark modes.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.canvas,
    required this.surface,
    required this.border,
    required this.primaryText,
    required this.secondaryText,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.secondaryContainer,
    required this.onSecondaryContainer,
    required this.statusPillBg,
    required this.statusPillText,
    required this.errorPillBg,
    required this.errorPillText,
    required this.warningPillBg,
    required this.warningPillText,
  });

  final Color canvas;
  final Color surface;
  final Color border;
  final Color primaryText;
  final Color secondaryText;
  final Color primaryContainer;
  final Color onPrimaryContainer;
  final Color secondaryContainer;
  final Color onSecondaryContainer;
  final Color statusPillBg;
  final Color statusPillText;
  final Color errorPillBg;
  final Color errorPillText;
  final Color warningPillBg;
  final Color warningPillText;

  static const AppColors light = AppColors(
    canvas: Color(0xFFF5F5F7),
    surface: Color(0xFFFFFFFF),
    border: Color(0xFFE5E5EA),
    primaryText: Color(0xFF111111),
    secondaryText: Color(0xFF6E6E73),
    primaryContainer: Color(0xFF111111),
    onPrimaryContainer: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFF0F0F2),
    onSecondaryContainer: Color(0xFF111111),
    statusPillBg: Color(0xFFE6F4EA),
    statusPillText: Color(0xFF137333),
    errorPillBg: Color(0xFFFCE8E6),
    errorPillText: Color(0xFFC5221F),
    warningPillBg: Color(0xFFFEF7E0),
    warningPillText: Color(0xFFB06000),
  );

  static const AppColors dark = AppColors(
    canvas: Color(0xFF121212),
    surface: Color(0xFF1E1E1E),
    border: Color(0xFF2C2C2E),
    primaryText: Color(0xFFF5F5F7),
    secondaryText: Color(0xFF98989D),
    primaryContainer: Color(0xFFF5F5F7),
    onPrimaryContainer: Color(0xFF111111),
    secondaryContainer: Color(0xFF2C2C2E),
    onSecondaryContainer: Color(0xFFF5F5F7),
    statusPillBg: Color(0xFF133822),
    statusPillText: Color(0xFF81C995),
    errorPillBg: Color(0xFF3E1816),
    errorPillText: Color(0xFFF28B82),
    warningPillBg: Color(0xFF3D2E10),
    warningPillText: Color(0xFFFDD663),
  );

  @override
  AppColors copyWith({
    Color? canvas,
    Color? surface,
    Color? border,
    Color? primaryText,
    Color? secondaryText,
    Color? primaryContainer,
    Color? onPrimaryContainer,
    Color? secondaryContainer,
    Color? onSecondaryContainer,
    Color? statusPillBg,
    Color? statusPillText,
    Color? errorPillBg,
    Color? errorPillText,
    Color? warningPillBg,
    Color? warningPillText,
  }) {
    return AppColors(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      border: border ?? this.border,
      primaryText: primaryText ?? this.primaryText,
      secondaryText: secondaryText ?? this.secondaryText,
      primaryContainer: primaryContainer ?? this.primaryContainer,
      onPrimaryContainer: onPrimaryContainer ?? this.onPrimaryContainer,
      secondaryContainer: secondaryContainer ?? this.secondaryContainer,
      onSecondaryContainer: onSecondaryContainer ?? this.onSecondaryContainer,
      statusPillBg: statusPillBg ?? this.statusPillBg,
      statusPillText: statusPillText ?? this.statusPillText,
      errorPillBg: errorPillBg ?? this.errorPillBg,
      errorPillText: errorPillText ?? this.errorPillText,
      warningPillBg: warningPillBg ?? this.warningPillBg,
      warningPillText: warningPillText ?? this.warningPillText,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      border: Color.lerp(border, other.border, t)!,
      primaryText: Color.lerp(primaryText, other.primaryText, t)!,
      secondaryText: Color.lerp(secondaryText, other.secondaryText, t)!,
      primaryContainer: Color.lerp(
        primaryContainer,
        other.primaryContainer,
        t,
      )!,
      onPrimaryContainer: Color.lerp(
        onPrimaryContainer,
        other.onPrimaryContainer,
        t,
      )!,
      secondaryContainer: Color.lerp(
        secondaryContainer,
        other.secondaryContainer,
        t,
      )!,
      onSecondaryContainer: Color.lerp(
        onSecondaryContainer,
        other.onSecondaryContainer,
        t,
      )!,
      statusPillBg: Color.lerp(statusPillBg, other.statusPillBg, t)!,
      statusPillText: Color.lerp(statusPillText, other.statusPillText, t)!,
      errorPillBg: Color.lerp(errorPillBg, other.errorPillBg, t)!,
      errorPillText: Color.lerp(errorPillText, other.errorPillText, t)!,
      warningPillBg: Color.lerp(warningPillBg, other.warningPillBg, t)!,
      warningPillText: Color.lerp(warningPillText, other.warningPillText, t)!,
    );
  }
}

/// Convenience getter for [AppColors] on [BuildContext].
extension AppColorsContext on BuildContext {
  AppColors get colors =>
      Theme.of(this).extension<AppColors>() ?? AppColors.light;
}

/// Centralized ThemeData builder for NoCapSender.
abstract final class AppTheme {
  static const double cardRadius = 18.0;
  static const double primarySquircleRadius = 14.0;
  static const double secondarySquareRadius = 12.0;
  static const double responsiveBreakpoint = 760.0;
  static const double maxContentWidth = 960.0;

  static const String _fontFamily = 'Inter';
  static const List<String> _fontFallback = <String>[
    'Segoe UI',
    'Roboto',
    'Helvetica Neue',
    'sans-serif',
  ];

  static ThemeData light() => _buildTheme(Brightness.light, AppColors.light);

  static ThemeData dark() => _buildTheme(Brightness.dark, AppColors.dark);

  static ThemeData _buildTheme(Brightness brightness, AppColors colors) {
    final isDark = brightness == Brightness.dark;
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: colors.primaryContainer,
      onPrimary: colors.onPrimaryContainer,
      secondary: colors.secondaryContainer,
      onSecondary: colors.onSecondaryContainer,
      error: colors.errorPillText,
      onError: colors.onPrimaryContainer,
      surface: colors.surface,
      onSurface: colors.primaryText,
      outline: colors.border,
    );

    final baseText = ThemeData(brightness: brightness).textTheme;
    final textTheme = baseText.apply(
      fontFamily: _fontFamily,
      fontFamilyFallback: _fontFallback,
      bodyColor: colors.primaryText,
      displayColor: colors.primaryText,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: _fontFamily,
      fontFamilyFallback: _fontFallback,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colors.canvas,
      canvasColor: colors.canvas,
      dividerColor: colors.border,
      cardColor: colors.surface,
      textTheme: textTheme.copyWith(
        headlineLarge: TextStyle(
          fontFamily: _fontFamily,
          fontFamilyFallback: _fontFallback,
          fontSize: 30,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.6,
          height: 1.15,
          color: colors.primaryText,
        ),
        headlineMedium: TextStyle(
          fontFamily: _fontFamily,
          fontFamilyFallback: _fontFallback,
          fontSize: 24,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          height: 1.2,
          color: colors.primaryText,
        ),
        titleLarge: TextStyle(
          fontFamily: _fontFamily,
          fontFamilyFallback: _fontFallback,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          color: colors.primaryText,
        ),
        titleMedium: TextStyle(
          fontFamily: _fontFamily,
          fontFamilyFallback: _fontFallback,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: colors.primaryText,
        ),
        bodyLarge: TextStyle(
          fontFamily: _fontFamily,
          fontFamilyFallback: _fontFallback,
          fontSize: 15,
          fontWeight: FontWeight.w400,
          color: colors.primaryText,
        ),
        bodyMedium: TextStyle(
          fontFamily: _fontFamily,
          fontFamilyFallback: _fontFallback,
          fontSize: 13.5,
          fontWeight: FontWeight.w400,
          color: colors.secondaryText,
        ),
        labelMedium: TextStyle(
          fontFamily: _fontFamily,
          fontFamilyFallback: _fontFallback,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.4,
          color: colors.secondaryText,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          side: BorderSide(color: colors.border, width: 1),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return colors.onPrimaryContainer;
          }
          return isDark ? colors.secondaryText : Colors.white;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return colors.primaryContainer;
          }
          return colors.secondaryContainer;
        }),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return colors.primaryContainer;
          }
          return Colors.transparent;
        }),
        checkColor: WidgetStateProperty.all(colors.onPrimaryContainer),
        side: BorderSide(color: colors.secondaryText, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colors.primaryContainer,
          foregroundColor: colors.onPrimaryContainer,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontWeight: FontWeight.w600,
            fontSize: 15,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.primaryText,
          backgroundColor: colors.surface,
          side: BorderSide(color: colors.border, width: 1),
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.canvas,
        hintStyle: TextStyle(color: colors.secondaryText, fontSize: 15),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colors.border, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colors.border, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colors.primaryText, width: 1.4),
        ),
      ),
      extensions: <ThemeExtension<dynamic>>[colors],
    );
  }
}
