// The app's ThemeData, built only from the Saaf Card tokens. Owner: Dhruv.
import 'package:flutter/material.dart';

import 'saaf_tokens.dart';

ThemeData buildSaafTheme() {
  const scheme = ColorScheme(
    brightness: Brightness.light,
    primary: SaafColors.blueButton,
    onPrimary: SaafColors.screen,
    primaryContainer: SaafColors.blueTint,
    onPrimaryContainer: SaafColors.blueText,
    secondary: SaafColors.greenButton,
    onSecondary: SaafColors.screen,
    secondaryContainer: SaafColors.greenTint,
    onSecondaryContainer: SaafColors.greenText,
    tertiary: SaafColors.amberText,
    onTertiary: SaafColors.screen,
    tertiaryContainer: SaafColors.amberTint,
    onTertiaryContainer: SaafColors.amberText,
    error: SaafColors.redButton,
    onError: SaafColors.screen,
    errorContainer: SaafColors.redTint,
    onErrorContainer: SaafColors.redText,
    surface: SaafColors.screen,
    onSurface: SaafColors.textBody,
    onSurfaceVariant: SaafColors.textMuted,
    surfaceContainerLowest: SaafColors.screen,
    surfaceContainerLow: SaafColors.card,
    surfaceContainer: SaafColors.card,
    outline: SaafColors.frame,
    outlineVariant: SaafColors.border,
  );

  final textTheme = TextTheme(
    displaySmall: SaafType.total,
    headlineSmall: SaafType.title,
    titleMedium: SaafType.row,
    bodyLarge: SaafType.body,
    bodyMedium: SaafType.body,
    labelLarge: SaafType.row.copyWith(fontWeight: FontWeight.w700),
    labelMedium: SaafType.meta,
    bodySmall: SaafType.meta,
  );

  final buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(SaafShape.rowRadius),
  );
  const minSize = Size(SaafShape.minTap, SaafShape.minTap);

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: SaafColors.screen,
    fontFamily: SaafFonts.latin,
    fontFamilyFallback: SaafFonts.fallback,
    textTheme: textTheme,
    dividerColor: SaafColors.border,
    cardTheme: CardThemeData(
      color: SaafColors.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SaafShape.cardRadius),
        side: const BorderSide(color: SaafColors.border),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: SaafColors.blueButton,
        foregroundColor: SaafColors.screen,
        minimumSize: minSize,
        shape: buttonShape,
        textStyle: textTheme.labelLarge,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: SaafColors.blueText,
        minimumSize: minSize,
        shape: buttonShape,
        side: const BorderSide(color: SaafColors.frame, width: 1.5),
        textStyle: textTheme.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: SaafColors.blueText,
        minimumSize: minSize,
        textStyle: textTheme.labelLarge,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: SaafColors.blueTint,
      labelStyle: SaafType.meta.copyWith(color: SaafColors.blueText),
      side: BorderSide.none,
      shape: const StadiumBorder(),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: SaafColors.card,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      labelStyle: SaafType.body.copyWith(color: SaafColors.textMuted),
      floatingLabelStyle: SaafType.meta.copyWith(color: SaafColors.blueText),
      helperStyle: SaafType.meta,
      errorStyle: SaafType.meta.copyWith(color: SaafColors.redText),
      errorMaxLines: 3,
      border: _inputBorder(SaafColors.frame, 1),
      enabledBorder: _inputBorder(SaafColors.frame, 1),
      focusedBorder: _inputBorder(SaafColors.blueButton, 2),
      errorBorder: _inputBorder(SaafColors.redButton, 1),
      focusedErrorBorder: _inputBorder(SaafColors.redButton, 2),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 76,
      backgroundColor: SaafColors.screen,
      surfaceTintColor: SaafColors.screen,
      elevation: 0,
      indicatorColor: SaafColors.blueTint,
      indicatorShape: const StadiumBorder(),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 22,
          color: states.contains(WidgetState.selected)
              ? SaafColors.blueButton
              : SaafColors.textMuted,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? SaafType.meta.copyWith(
                color: SaafColors.blueText,
                fontWeight: FontWeight.w700,
              )
            : SaafType.meta.copyWith(fontWeight: FontWeight.w500),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: SaafColors.textStrong,
      contentTextStyle: SaafType.body.copyWith(color: SaafColors.screen),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SaafShape.rowRadius),
      ),
    ),
  );
}

OutlineInputBorder _inputBorder(Color color, double width) =>
    OutlineInputBorder(
      borderRadius: BorderRadius.circular(SaafShape.rowRadius),
      borderSide: BorderSide(color: color, width: width),
    );
