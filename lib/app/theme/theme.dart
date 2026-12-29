// Dark Material 3 theme built from the mockup tokens.
//
// Components in lib/ui/ draw most things themselves from PdColors/PdText so
// they match the mockup pixel for pixel. The ThemeData below makes stock
// Material widgets (dialogs, sheets, inputs, ripples) fit the same palette.

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

TextTheme _textTheme() {
  TextStyle t(double size, FontWeight w, [Color c = PdColors.text]) => TextStyle(
        fontFamily: PdFonts.sans,
        fontFamilyFallback: PdFonts.sansFallback,
        fontSize: size,
        fontWeight: w,
        color: c,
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
    bodySmall: t(PdFontSize.s12_5, FontWeight.w400, PdColors.muted),
    labelLarge: t(PdFontSize.s14, FontWeight.w500),
    labelMedium: t(PdFontSize.s12_5, FontWeight.w500),
    labelSmall: t(PdFontSize.s10_5, FontWeight.w700),
  );
}

const ColorScheme pdColorScheme = ColorScheme(
  brightness: Brightness.dark,
  primary: PdColors.primary,
  onPrimary: PdColors.onPrimary,
  primaryContainer: PdColors.pc,
  onPrimaryContainer: PdColors.onPc,
  secondary: PdColors.onPc,
  onSecondary: PdColors.onPrimary,
  secondaryContainer: PdColors.sc,
  onSecondaryContainer: PdColors.onPc,
  tertiary: PdColors.warn,
  onTertiary: PdColors.onWarn,
  tertiaryContainer: PdColors.warnC,
  onTertiaryContainer: PdColors.text,
  error: PdColors.danger,
  onError: PdColors.onBadge,
  errorContainer: PdColors.dangerC,
  onErrorContainer: PdColors.danger,
  surface: PdColors.bg,
  onSurface: PdColors.text,
  onSurfaceVariant: PdColors.muted,
  surfaceDim: PdColors.bg,
  surfaceBright: PdColors.highest,
  surfaceContainerLowest: PdColors.bg,
  surfaceContainerLow: PdColors.low,
  surfaceContainer: PdColors.elev,
  surfaceContainerHigh: PdColors.high,
  surfaceContainerHighest: PdColors.highest,
  outline: PdColors.outline,
  outlineVariant: PdColors.border,
  shadow: Colors.black,
  scrim: Colors.black,
  inverseSurface: PdColors.text,
  onInverseSurface: PdColors.bg,
  inversePrimary: PdColors.onPrimary,
  surfaceTint: Colors.transparent,
);

/// Typography whose geometry themes carry no line heights.
///
/// ThemeData (and Theme.of, through ThemeData.localize) merges the text theme
/// over Material's 2021 geometry, which sets bodyMedium height 1.43,
/// bodyLarge 1.5 and so on. Every PdText style that leaves `height` unset
/// (CSS `line-height: normal`) would inherit those inside a Material,
/// InkWell or TextField and grow by a few pixels. Using our own sizes as the
/// geometry keeps the font's normal line box everywhere.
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

/// Pages come in from the right and go back there, on Android as on iOS.
const pdPageTransitions = PageTransitionsTheme(
  builders: {
    TargetPlatform.android: CupertinoPageTransitionsBuilder(),
    TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
  },
);

ThemeData buildPdTheme() {
  final text = _textTheme();
  return ThemeData(
    useMaterial3: true,
    typography: _typography(text),
    brightness: Brightness.dark,
    colorScheme: pdColorScheme,
    fontFamily: PdFonts.sans,
    textTheme: text,
    primaryTextTheme: text,
    scaffoldBackgroundColor: PdColors.bg,
    canvasColor: PdColors.bg,
    dividerColor: PdColors.border,
    splashFactory: InkRipple.splashFactory,
    pageTransitionsTheme: pdPageTransitions,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    iconTheme: const IconThemeData(color: PdColors.muted, size: PdSize.iconButtonIcon),
    dividerTheme: const DividerThemeData(color: PdColors.border, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: PdColors.bg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: PdColors.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      toolbarHeight: PdSize.appBar,
      titleTextStyle: PdText.appBarTitle,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: PdColors.elev,
      modalBackgroundColor: PdColors.elev,
      surfaceTintColor: Colors.transparent,
      modalBarrierColor: PdColors.scrim,
      elevation: 0,
      modalElevation: 0,
      showDragHandle: false,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(PdRadius.r28)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: PdColors.elev,
      surfaceTintColor: Colors.transparent,
      barrierColor: PdColors.scrim,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(PdRadius.r28)),
      titleTextStyle: PdText.sheetTitle,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: PdColors.high,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(PdRadius.r6)),
      textStyle: PdText.menuItem,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: PdColors.high,
      contentTextStyle: PdText.chat,
      behavior: SnackBarBehavior.floating,
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      border: InputBorder.none,
      hintStyle: PdText.composerPlaceholder,
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: PdColors.primary,
      selectionColor: PdColors.codeLineHighlight,
      selectionHandleColor: PdColors.primary,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? PdColors.onPrimary : PdColors.outline),
      trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? PdColors.primary : PdColors.highest),
      trackOutlineColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? PdColors.primary : PdColors.outline),
    ),
  );
}
