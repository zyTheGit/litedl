import 'package:flutter/material.dart';

@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.bgCanvas,
    required this.bgSurface,
    required this.bgSecondary,
    required this.textPrimary,
    required this.textMuted,
    required this.borderHairline,
    required this.accent,
    required this.accentSoft,
    required this.onAccent,
    required this.statusDownloading,
    required this.statusCompleted,
    required this.statusPaused,
    required this.statusError,
    required this.scrim,
  });

  final Color bgCanvas;
  final Color bgSurface;
  final Color bgSecondary;
  final Color textPrimary;
  final Color textMuted;
  final Color borderHairline;
  final Color accent;
  final Color accentSoft;
  final Color onAccent;
  final Color statusDownloading;
  final Color statusCompleted;
  final Color statusPaused;
  final Color statusError;
  final Color scrim;

  static const light = AppColors(
    bgCanvas: Color(0xFFF6F7F8),
    bgSurface: Color(0xFFFFFFFF),
    bgSecondary: Color(0xFFECEFF2),
    textPrimary: Color(0xFF11161C),
    textMuted: Color(0xFF52606D),
    borderHairline: Color(0xFFDCE2E8),
    accent: Color(0xFF155EEF),
    accentSoft: Color(0x1A155EEF),
    onAccent: Color(0xFFFFFFFF),
    statusDownloading: Color(0xFF155EEF),
    statusCompleted: Color(0xFF0E8A50),
    statusPaused: Color(0xFFB4690E),
    statusError: Color(0xFFC92A2A),
    scrim: Color(0x730B0F14),
  );

  static const dark = AppColors(
    bgCanvas: Color(0xFF0B0F14),
    bgSurface: Color(0xFF121821),
    bgSecondary: Color(0xFF1A222E),
    textPrimary: Color(0xFFF2F5F8),
    textMuted: Color(0xFF93A1B1),
    borderHairline: Color(0x17FFFFFF),
    accent: Color(0xFF4C8DFF),
    accentSoft: Color(0x244C8DFF),
    onAccent: Color(0xFFFFFFFF),
    statusDownloading: Color(0xFF4C8DFF),
    statusCompleted: Color(0xFF34D399),
    statusPaused: Color(0xFFF59E0B),
    statusError: Color(0xFFF87171),
    scrim: Color(0xA3000000),
  );

  @override
  AppColors copyWith({
    Color? bgCanvas,
    Color? bgSurface,
    Color? bgSecondary,
    Color? textPrimary,
    Color? textMuted,
    Color? borderHairline,
    Color? accent,
    Color? accentSoft,
    Color? onAccent,
    Color? statusDownloading,
    Color? statusCompleted,
    Color? statusPaused,
    Color? statusError,
    Color? scrim,
  }) {
    return AppColors(
      bgCanvas: bgCanvas ?? this.bgCanvas,
      bgSurface: bgSurface ?? this.bgSurface,
      bgSecondary: bgSecondary ?? this.bgSecondary,
      textPrimary: textPrimary ?? this.textPrimary,
      textMuted: textMuted ?? this.textMuted,
      borderHairline: borderHairline ?? this.borderHairline,
      accent: accent ?? this.accent,
      accentSoft: accentSoft ?? this.accentSoft,
      onAccent: onAccent ?? this.onAccent,
      statusDownloading: statusDownloading ?? this.statusDownloading,
      statusCompleted: statusCompleted ?? this.statusCompleted,
      statusPaused: statusPaused ?? this.statusPaused,
      statusError: statusError ?? this.statusError,
      scrim: scrim ?? this.scrim,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      bgCanvas: Color.lerp(bgCanvas, other.bgCanvas, t)!,
      bgSurface: Color.lerp(bgSurface, other.bgSurface, t)!,
      bgSecondary: Color.lerp(bgSecondary, other.bgSecondary, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      borderHairline: Color.lerp(borderHairline, other.borderHairline, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      statusDownloading: Color.lerp(statusDownloading, other.statusDownloading, t)!,
      statusCompleted: Color.lerp(statusCompleted, other.statusCompleted, t)!,
      statusPaused: Color.lerp(statusPaused, other.statusPaused, t)!,
      statusError: Color.lerp(statusError, other.statusError, t)!,
      scrim: Color.lerp(scrim, other.scrim, t)!,
    );
  }
}

extension AppColorsX on BuildContext {
  AppColors get appColors => Theme.of(this).extension<AppColors>() ?? AppColors.light;
}

class AppTypography {
  static const title = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.36,
    height: 1.3,
  );

  static const body = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w400,
    height: 1.45,
  );

  static const bodyMedium = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w500,
    height: 1.45,
  );

  static const bodySemiBold = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w600,
    height: 1.45,
  );

  static const meta = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w400,
    height: 1.4,
  );

  static const metaMedium = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    height: 1.4,
  );

  static const metaSemiBold = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w600,
    height: 1.4,
  );

  static TextStyle tabular(TextStyle base) => base.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
      );
}

ThemeData buildAppTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final colors = isDark ? AppColors.dark : AppColors.light;

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    scaffoldBackgroundColor: colors.bgCanvas,
    canvasColor: colors.bgSurface,
    dividerColor: colors.borderHairline,
    colorScheme: ColorScheme(
      brightness: brightness,
      primary: colors.accent,
      onPrimary: colors.onAccent,
      secondary: colors.accent,
      onSecondary: colors.onAccent,
      error: colors.statusError,
      onError: Colors.white,
      surface: colors.bgSurface,
      onSurface: colors.textPrimary,
    ),
    textTheme: TextTheme(
      titleLarge: AppTypography.title.copyWith(color: colors.textPrimary),
      bodyLarge: AppTypography.body.copyWith(color: colors.textPrimary),
      bodyMedium: AppTypography.body.copyWith(color: colors.textPrimary),
      bodySmall: AppTypography.meta.copyWith(color: colors.textMuted),
      labelLarge: AppTypography.bodyMedium.copyWith(color: colors.textPrimary),
      labelMedium: AppTypography.metaMedium.copyWith(color: colors.textMuted),
    ),
    splashFactory: InkRipple.splashFactory,
    splashColor: colors.accent.withValues(alpha: 0.12),
    highlightColor: colors.textPrimary.withValues(alpha: 0.06),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        overlayColor: _PressedOverlayProperty(
          colors.textPrimary.withValues(alpha: 0.10),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        overlayColor: _PressedOverlayProperty(
          colors.textPrimary.withValues(alpha: 0.10),
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        overlayColor: _PressedOverlayProperty(
          colors.onAccent.withValues(alpha: 0.18),
        ),
      ),
    ),
    extensions: <ThemeExtension<dynamic>>[colors],
  );
}

class _PressedOverlayProperty implements WidgetStateProperty<Color?> {
  const _PressedOverlayProperty(this.pressedColor);

  final Color pressedColor;

  @override
  Color? resolve(Set<WidgetState> states) =>
      states.contains(WidgetState.pressed) ? pressedColor : null;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _PressedOverlayProperty && other.pressedColor == pressedColor;

  @override
  int get hashCode => pressedColor.hashCode;
}
