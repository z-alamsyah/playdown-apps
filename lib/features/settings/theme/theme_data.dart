// ThemeData for any palette (SET-3). The same theme as
// lib/app/theme/theme.dart `buildPdTheme()` (dark), with the colours and the
// brightness of [palette], so stock Material widgets (dialogs, sheets,
// inputs, ripples, the keyboard's appearance, selection handles) follow the
// chosen theme too.
//
// `buildPdThemeFor(PdPalettes.dark)` equals `buildPdTheme()` colour for
// colour; app.dart can switch to it without moving a golden.
//
// Owner: W5-B (settings + theme).

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/theme.dart' show pdPageTransitions;
import '../../../app/theme/tokens.dart' show PdFonts, PdFontSize, PdRadius, PdSize, PdText;
import 'palettes.dart';
import 'themed_color.dart';

TextTheme _textTheme(Color text, Color muted) {
  TextStyle t(double size, FontWeight w, [Color? c]) => TextStyle(
    fontFamily: PdFonts.sans,
    fontFamilyFallback: PdFonts.sansFallback,
    fontSize: size,
    fontWeight: w,
    color: c ?? text,
    letterSpacing: 0,
    leadingDistribution: TextLeadingDistribution.even,
  );
  return TextTheme(
    displayLarge: t(PdFontSize.s26, FontWeight.w500),
    displayMedium: t(PdFontSize.s24, FontWeight.w400),
    displaySmall: t(PdFontSize.s22, FontWeight.w400),
    headlineLarge: t(PdFontSize.s24, FontWeight.w400),
    headlineMedium: t(PdFontSize.s22, FontWeight.w400),
    headlineSmall: t(PdFontSize.s20, FontWeight.w400),
    titleLarge: t(PdFontSize.s22, FontWeight.w400),
    titleMedium: t(PdFontSize.s15_5, FontWeight.w500),
    titleSmall: t(PdFontSize.s13_5, FontWeight.w600),
    bodyLarge: t(PdFontSize.s15, FontWeight.w400),
    bodyMedium: t(PdFontSize.s14_5, FontWeight.w400),
    bodySmall: t(PdFontSize.s12_5, FontWeight.w400, muted),
    labelLarge: t(PdFontSize.s14, FontWeight.w500),
    labelMedium: t(PdFontSize.s12_5, FontWeight.w500),
    labelSmall: t(PdFontSize.s10_5, FontWeight.w700),
  );
}

/// Typography without line heights (see theme.dart `_typography`).
Typography _typography(TextTheme text) {
  TextStyle? g(TextStyle? s) => s == null
      ? null
      : TextStyle(
          inherit: true,
          fontSize: s.fontSize,
          fontWeight: s.fontWeight,
          letterSpacing: s.letterSpacing,
          textBaseline: TextBaseline.alphabetic,
          leadingDistribution: TextLeadingDistribution.even,
        );
  final geometry = TextTheme(
    displayLarge: g(text.displayLarge),
    displayMedium: g(text.displayMedium),
    displaySmall: g(text.displaySmall),
    headlineLarge: g(text.headlineLarge),
    headlineMedium: g(text.headlineMedium),
    headlineSmall: g(text.headlineSmall),
    titleLarge: g(text.titleLarge),
    titleMedium: g(text.titleMedium),
    titleSmall: g(text.titleSmall),
    bodyLarge: g(text.bodyLarge),
    bodyMedium: g(text.bodyMedium),
    bodySmall: g(text.bodySmall),
    labelLarge: g(text.labelLarge),
    labelMedium: g(text.labelMedium),
    labelSmall: g(text.labelSmall),
  );
  return Typography.material2021(englishLike: geometry, dense: geometry, tall: geometry);
}

/// The Material colour scheme of [p] (theme.dart `pdColorScheme` for dark).
ColorScheme pdColorSchemeFor(PdPalette p) {
  Color c(PdTone t) => p[t];
  return ColorScheme(
    brightness: p.brightness,
    primary: c(PdTone.primary),
    onPrimary: c(PdTone.onPrimary),
    primaryContainer: c(PdTone.pc),
    onPrimaryContainer: c(PdTone.onPc),
    secondary: c(PdTone.onPc),
    onSecondary: c(PdTone.onPrimary),
    secondaryContainer: c(PdTone.sc),
    onSecondaryContainer: c(PdTone.onPc),
    tertiary: c(PdTone.warn),
    onTertiary: c(PdTone.onWarn),
    tertiaryContainer: c(PdTone.warnC),
    onTertiaryContainer: c(PdTone.text),
    error: c(PdTone.danger),
    onError: const Color(0xFFFFFFFF), // PdColors.onBadge
    errorContainer: c(PdTone.dangerC),
    onErrorContainer: c(PdTone.danger),
    surface: c(PdTone.bg),
    onSurface: c(PdTone.text),
    onSurfaceVariant: c(PdTone.muted),
    surfaceDim: c(PdTone.bg),
    surfaceBright: c(PdTone.highest),
    surfaceContainerLowest: c(PdTone.bg),
    surfaceContainerLow: c(PdTone.low),
    surfaceContainer: c(PdTone.elev),
    surfaceContainerHigh: c(PdTone.high),
    surfaceContainerHighest: c(PdTone.highest),
    outline: c(PdTone.outline),
    outlineVariant: c(PdTone.border),
    shadow: Colors.black,
    scrim: Colors.black,
    inverseSurface: c(PdTone.text),
    onInverseSurface: c(PdTone.bg),
    inversePrimary: c(PdTone.onPrimary),
    surfaceTint: Colors.transparent,
  );
}

/// The app theme for palette [p].
ThemeData buildPdThemeFor(PdPalette p) {
  Color c(PdTone t) => p[t];
  final text = _textTheme(c(PdTone.text), c(PdTone.muted));
  const scrim = Color(0x8C000000); // PdColors.scrim, the same in every theme
  return ThemeData(
    useMaterial3: true,
    typography: _typography(text),
    brightness: p.brightness,
    colorScheme: pdColorSchemeFor(p),
    fontFamily: PdFonts.sans,
    textTheme: text,
    primaryTextTheme: text,
    scaffoldBackgroundColor: c(PdTone.bg),
    canvasColor: c(PdTone.bg),
    dividerColor: c(PdTone.border),
    splashFactory: InkRipple.splashFactory,
    pageTransitionsTheme: pdPageTransitions,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    iconTheme: IconThemeData(color: c(PdTone.muted), size: PdSize.iconButtonIcon),
    dividerTheme: DividerThemeData(color: c(PdTone.border), thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: c(PdTone.bg),
      surfaceTintColor: Colors.transparent,
      foregroundColor: c(PdTone.text),
      elevation: 0,
      scrolledUnderElevation: 0,
      toolbarHeight: PdSize.appBar,
      titleTextStyle: PdText.appBarTitle.copyWith(color: c(PdTone.text)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c(PdTone.elev),
      modalBackgroundColor: c(PdTone.elev),
      surfaceTintColor: Colors.transparent,
      modalBarrierColor: scrim,
      elevation: 0,
      modalElevation: 0,
      showDragHandle: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(PdRadius.r28)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c(PdTone.elev),
      surfaceTintColor: Colors.transparent,
      barrierColor: scrim,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(PdRadius.r28)),
      titleTextStyle: PdText.sheetTitle.copyWith(color: c(PdTone.text)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c(PdTone.high),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(PdRadius.r6)),
      textStyle: PdText.menuItem.copyWith(color: c(PdTone.text)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c(PdTone.high),
      contentTextStyle: PdText.chat.copyWith(color: c(PdTone.text)),
      behavior: SnackBarBehavior.floating,
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      border: InputBorder.none,
      hintStyle: PdText.composerPlaceholder.copyWith(color: c(PdTone.faint)),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: c(PdTone.primary),
      selectionColor: c(PdTone.codeLineHighlight),
      selectionHandleColor: c(PdTone.primary),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c(PdTone.onPrimary) : c(PdTone.outline),
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c(PdTone.primary) : c(PdTone.highest),
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c(PdTone.primary) : c(PdTone.outline),
      ),
    ),
  );
}
