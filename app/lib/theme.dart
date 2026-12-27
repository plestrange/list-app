/// The app's look, ported from Dead Bug (design direction D, "calm + trends"):
/// a warm off-white ground, white cards with soft corners, one green accent and
/// Manrope throughout. The workout-only colours are left out; [SyncColors]
/// carries the one extra colour this app needs, for "not synced yet".
library;

import 'package:flutter/material.dart';

/// The palette, for the rare widget that needs a colour the scheme lacks.
abstract final class AppColors {
  static const seed = Color(0xFF2E7D6B);
  static const ground = Color(0xFFF5F4EF);
  static const card = Color(0xFFFFFFFF);
  static const ink = Color(0xFF1C1E1D);
  static const muted = Color(0xFF5E625F);
  static const line = Color(0xFFE3E1DA);
  static const softAccent = Color(0xFFE1EFEB);

  /// The accent for small text on [ground]: [seed] is just under 4.5:1 there.
  static const accentText = Color(0xFF24685A);

  /// "Not synced yet" text: dark enough for 4.5:1 on white and on [ground].
  static const pendingUpload = Color(0xFF8A5A12);
}

/// Colours outside the Material scheme, by light/dark.
@immutable
class SyncColors extends ThemeExtension<SyncColors> {
  const SyncColors({required this.pending});

  static const light = SyncColors(pending: AppColors.pendingUpload);
  static const dark = SyncColors(pending: Color(0xFFE8B66B));

  /// Marks changes that haven't reached the server yet.
  final Color pending;

  @override
  SyncColors copyWith({Color? pending}) =>
      SyncColors(pending: pending ?? this.pending);

  @override
  SyncColors lerp(SyncColors? other, double t) {
    if (other == null) return this;
    return SyncColors(pending: Color.lerp(pending, other.pending, t)!);
  }
}

ThemeData buildLightTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: AppColors.seed).copyWith(
    primary: AppColors.seed,
    onPrimary: Colors.white,
    primaryContainer: AppColors.softAccent,
    onPrimaryContainer: AppColors.ink,
    secondaryContainer: AppColors.softAccent,
    onSecondaryContainer: AppColors.ink,
    surface: AppColors.ground,
    onSurface: AppColors.ink,
    onSurfaceVariant: AppColors.muted,
    surfaceContainerLowest: AppColors.card,
    surfaceContainerLow: AppColors.card,
    surfaceContainer: AppColors.card,
    surfaceContainerHigh: const Color(0xFFEFEEE8),
    surfaceContainerHighest: const Color(0xFFE9E8E1),
    outline: const Color(0xFF8C908D),
    outlineVariant: AppColors.line,
  );
  return _build(scheme, SyncColors.light);
}

ThemeData buildDarkTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: AppColors.seed,
        brightness: Brightness.dark,
      ).copyWith(
        surface: const Color(0xFF131514),
        surfaceContainerLowest: const Color(0xFF1B1E1C),
        surfaceContainerLow: const Color(0xFF1B1E1C),
        surfaceContainer: const Color(0xFF1F2220),
        outlineVariant: const Color(0xFF353A37),
      );
  return _build(scheme, SyncColors.dark);
}

ThemeData _build(ColorScheme scheme, SyncColors sync) {
  final base = ThemeData(colorScheme: scheme, fontFamily: 'Manrope');
  final t = base.textTheme;
  const tabular = [FontFeature.tabularFigures()];
  final text = t.copyWith(
    displayLarge: t.displayLarge?.copyWith(
      fontWeight: FontWeight.w800,
      letterSpacing: -1.5,
      fontFeatures: tabular,
    ),
    displayMedium: t.displayMedium?.copyWith(
      fontWeight: FontWeight.w800,
      letterSpacing: -1,
      fontFeatures: tabular,
    ),
    displaySmall: t.displaySmall?.copyWith(
      fontWeight: FontWeight.w800,
      letterSpacing: -0.8,
    ),
    headlineLarge: t.headlineLarge?.copyWith(
      fontWeight: FontWeight.w800,
      letterSpacing: -0.6,
    ),
    headlineMedium: t.headlineMedium?.copyWith(
      fontWeight: FontWeight.w800,
      letterSpacing: -0.5,
    ),
    headlineSmall: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
    titleLarge: t.titleLarge?.copyWith(fontWeight: FontWeight.w800),
    titleMedium: t.titleMedium?.copyWith(fontWeight: FontWeight.w700),
    titleSmall: t.titleSmall?.copyWith(fontWeight: FontWeight.w700),
    labelLarge: t.labelLarge?.copyWith(fontWeight: FontWeight.w700),
    labelMedium: t.labelMedium?.copyWith(fontWeight: FontWeight.w600),
  );

  final rounded16 = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(16),
  );
  final buttonText = text.labelLarge?.copyWith(fontSize: 16);

  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: scheme.surface,
    extensions: [sync],
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.headlineSmall?.copyWith(color: scheme.onSurface),
    ),
    cardTheme: CardThemeData(
      color: scheme.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: scheme.onSurfaceVariant,
      selectedColor: scheme.onSurface,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: rounded16,
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: rounded16,
        textStyle: buttonText,
        foregroundColor: scheme.onSurface,
        backgroundColor: scheme.surfaceContainerLowest,
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 44),
        textStyle: text.labelLarge,
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      elevation: 2,
      highlightElevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      extendedTextStyle: buttonText,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surfaceContainerLowest,
      elevation: 0,
      indicatorColor: scheme.secondaryContainer,
      selectedLabelTextStyle: text.labelMedium?.copyWith(
        fontWeight: FontWeight.w700,
        color: scheme.onSurface,
      ),
      unselectedLabelTextStyle: text.labelMedium?.copyWith(
        fontWeight: FontWeight.w600,
        color: scheme.onSurfaceVariant,
      ),
      selectedIconTheme: IconThemeData(color: scheme.primary),
      unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      indicatorColor: scheme.secondaryContainer,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => text.labelMedium?.copyWith(
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w600,
          color: states.contains(WidgetState.selected)
              ? scheme.onSurface
              : scheme.onSurfaceVariant,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.onSurfaceVariant,
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: scheme.surfaceContainerLowest,
      selectedColor: scheme.secondaryContainer,
      side: BorderSide(color: scheme.outlineVariant),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      labelStyle: text.labelLarge?.copyWith(
        color: scheme.onSurface,
        fontWeight: FontWeight.w600,
      ),
    ),
    searchBarTheme: SearchBarThemeData(
      backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerLowest),
      surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      elevation: const WidgetStatePropertyAll(0),
      side: WidgetStatePropertyAll(BorderSide(color: scheme.outlineVariant)),
      constraints: const BoxConstraints(minHeight: 48),
      hintStyle: WidgetStatePropertyAll(
        text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: scheme.outline,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: scheme.outlineVariant,
      linearMinHeight: 6,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1),
  );
}
