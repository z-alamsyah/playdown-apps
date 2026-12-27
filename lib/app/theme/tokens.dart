// Design tokens copied from design/mockup.html (mockup v5).
//
// Every value here comes from the mockup CSS: the :root variables, plus the
// colours, sizes and radii used inline or in component rules. Keep names close
// to the CSS so a reviewer can grep both sides. Do not invent values here; if a
// screen needs a value that is not in the mockup, put it in the screen file.

import '../../features/settings/theme/themed_color.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Colours. `:root` variables first, then every other colour the mockup uses.
abstract final class PdColors {
  // ---- :root ----
  static const bg = PdThemeColor(PdTone.bg, 0xFF0D1117); // --bg
  static const low = PdThemeColor(PdTone.low, 0xFF11161D); // --low
  static const elev = PdThemeColor(PdTone.elev, 0xFF161B22); // --elev
  static const high = PdThemeColor(PdTone.high, 0xFF1C2229); // --high
  static const highest = PdThemeColor(PdTone.highest, 0xFF21262D); // --highest
  static const border = PdThemeColor(PdTone.border, 0xFF30363D); // --border
  static const outline = PdThemeColor(PdTone.outline, 0xFF4B535D); // --outline
  static const text = PdThemeColor(PdTone.text, 0xFFE6EDF3); // --text
  static const muted = PdThemeColor(PdTone.muted, 0xFF8D96A0); // --muted
  static const faint = PdThemeColor(PdTone.faint, 0xFF6E7681); // --faint
  static const primary = PdThemeColor(PdTone.primary, 0xFF58A6FF); // --primary
  static const onPrimary = PdThemeColor(PdTone.onPrimary, 0xFF08213F); // --on-primary
  static const pc = PdThemeColor(PdTone.pc, 0xFF15304F); // --pc (primary container)
  static const onPc = PdThemeColor(PdTone.onPc, 0xFFA8D0FF); // --on-pc
  static const sc = PdThemeColor(PdTone.sc, 0xFF172433); // --sc (secondary container)
  static const ok = PdThemeColor(PdTone.ok, 0xFF3FB950); // --ok
  static const warn = PdThemeColor(PdTone.warn, 0xFFD29922); // --warn
  static const warnC = PdThemeColor(PdTone.warnC, 0xFF2B230F); // --warn-c (warn container)
  static const danger = PdThemeColor(PdTone.danger, 0xFFF85149); // --danger

  // ---- inline / component colours ----
  static const page = Color(0xFF05070A); // body background behind the device
  static const bezel = Color(0xFF20252C); // .phone / .tablet border
  static const gestureBar = Color(0xFFC9D1D9); // .gesture i (drawn at 0.7 opacity)
  static const badge = PdThemeColor(PdTone.badge, 0xFF1F6FEB); // .badge background ("UI")
  static const onBadge = Color(0xFFFFFFFF); // .badge text, .bdg text, .cb.rec icon
  static const userBubble = PdThemeColor(PdTone.userBubble, 0xFF1F3A5F); // .ububble
  static const folderIcon = PdThemeColor(PdTone.folderIcon, 0xFF6CA4F8); // .tree .fo svg, .ptab svg, folder avatars
  static const onWarn = PdThemeColor(PdTone.onWarn, 0xFF1B1300); // text on --warn (.ptab .nb, .rail .rb before v5b)
  static const sysDialog = PdThemeColor(PdTone.sysDialog, 0xFF2A2F36); // .sysdlg (Android permission dialog)
  static const logoStart = Color(0xFF1F6FEB); // .logo gradient start (135deg)
  static const logoEnd = Color(0xFF58A6FF); // .logo gradient end
  static const dangerC = PdThemeColor(PdTone.dangerC, 0xFF3A1416); // .row.danger .ic background
  static const dangerSub = PdThemeColor(PdTone.dangerSub, 0xFFF0A0A0); // P4c "Bypass permissions" subtitle
  static const terminalBg = Color(0xFF010409); // T4 terminal panel
  static const terminalText = Color(0xFFC9D1D9); // T4 terminal text (always on terminalBg, not themed)
  // Soft body text (#c9d1d9) on themed surfaces (chat background pill). Same
  // dark value as terminalText, but follows the palette: it shares the `.ext.md`
  // tone (#c9d1d9 dark, #adbac7 dimmed, #57606a light). W5A-2.
  static const softText = extMd;
  static const newGreen = Color(0xFF7EE787); // .new / .pick (mockup doc only, not UI)

  // code syntax (.kw .str .fn .cm)
  static const codeKeyword = PdThemeColor(PdTone.codeKeyword, 0xFFFF7B72); // .kw
  static const codeString = PdThemeColor(PdTone.codeString, 0xFFA5D6FF); // .str
  static const codeFunction = PdThemeColor(PdTone.codeFunction, 0xFFD2A8FF); // .fn
  static const codeComment = faint; // .cm

  // file-type labels (.ext.*): text colour + translucent background
  static const extTs = PdThemeColor(PdTone.extTs, 0xFF58A6FF);
  static const extTsBg = PdThemeColor(PdTone.extTsBg, 0x2158A6FF); // rgba(88,166,255,.13)
  static const extMd = PdThemeColor(PdTone.extMd, 0xFFC9D1D9);
  static const extMdBg = PdThemeColor(PdTone.extMdBg, 0x1FC9D1D9); // rgba(201,209,217,.12)
  static const extJson = PdThemeColor(PdTone.extJson, 0xFFE3B341);
  static const extJsonBg = PdThemeColor(PdTone.extJsonBg, 0x21E3B341); // rgba(227,179,65,.13)

  // translucent overlays
  static const scrim = Color(0x8C000000); // .scrim rgba(0,0,0,.55)
  static const scrimLight = Color(0x59000000); // P7c scrim rgba(0,0,0,.35)
  static const inlineCodeBg = PdThemeColor(PdTone.inlineCodeBg, 0x12FFFFFF); // code.k / .pv code rgba(255,255,255,.07)
  static const codeLineHighlight = PdThemeColor(PdTone.codeLineHighlight, 0x1F58A6FF); // .code .hl rgba(88,166,255,.12)
  static const annotationBg = PdThemeColor(PdTone.annotationBg, 0x24D29922); // .code .an rgba(210,153,34,.14)
  static const findMatchBg = PdThemeColor(PdTone.findMatchBg, 0x73D29922); // .code .fm rgba(210,153,34,.45)
  static const sliderHalo = PdThemeColor(PdTone.sliderHalo, 0x4058A6FF); // .slider .stop.sel ring rgba(88,166,255,.25)

  // shadows
  static const shadow45 = Color(0x73000000); // rgba(0,0,0,.45) .fab .fabmenu .mi
  static const shadow50 = Color(0x80000000); // rgba(0,0,0,.5) .menu .mini-chip .sendbar .toast-more
  static const shadow55 = Color(0x8C000000); // rgba(0,0,0,.55) device shadow
  static const shadow60 = Color(0x99000000); // rgba(0,0,0,.6) .dialog .toast .stab.drag

  // Settings theme previews (.th .pv2)
  static const themeLightBg = Color(0xFFF6F8FA);
  static const themeDimmedBg = Color(0xFF22272E);
  static const themeDimmedAccent = Color(0xFF539BF5);
  static const themeDimmedLine = Color(0xFF444C56);
  static const themeWhite = Color(0xFFFFFFFF);
  static const themeLightBorder = Color(0xFFD0D7DE);
  static const themeLightAccent = Color(0xFF0969DA);

  /// Status dots (.d / .st / .sic i): ok = connected/finished, run = working,
  /// ask = needs you, off = idle/offline.
  static const dotOk = ok;
  static const dotRun = primary;
  static const dotAsk = warn;
  static const dotOff = faint;
}

/// Font sizes used in the mockup CSS (px == logical px at DPR 1).
/// CSS `box-shadow` blur radii converted to Flutter [BoxShadow.blurRadius].
///
/// CSS blurs with sigma = blur / 2; Flutter uses sigma = blurRadius × 0.57735
/// + 0.5. Passing the CSS number straight through makes shadows softer and
/// wider than the mockup, so every shadow uses these values.
abstract final class PdShadowBlur {
  /// blurRadius for a CSS blur of [css] px.
  static double css(double css) => (css / 2 - 0.5) / 0.57735;

  static const css16 = 12.990; // 0 6px 16px  .toast-more
  static const css18 = 14.722; // 0 6px 18px  .fab .fabmenu .mi
  static const css22 = 18.187; // 0 8px 22px  .sendbar
  static const css24 = 19.919; // 0 8px 24px  .menu, 0 10px 24px .stab.drag
  static const css32 = 26.847; // 0 12px 32px .toast
  static const css50 = 42.436; // 0 20px 50px .dialog
}

abstract final class PdFontSize {
  static const double s9_5 = 9.5; // .ext
  static const double s10 = 10; // .rail .ri .rb
  static const double s10_5 = 10.5; // .badge .bdg .rail .rl
  static const double s11 = 11; // .ttab small, .ptab small, .ptab .nb
  static const double s11_5 = 11.5; // .tree .gs, .rcap small, .legend, .slider-l
  static const double s12 = 12; // .time .utime .meta .small .tool span .stat span .side h6
  static const double s12_5 = 12.5; // .status .where .tab .code .rs .navLabel
  static const double s13 = 13; // .tool table.md .btn.sm .crumbs .ftab .phead .stab
  static const double s13_5 = 13.5; // .sec .chip .pv .fb .seg .model .sheet .sub
  static const double s14 = 14; // .btn .tree .ptabs
  static const double s14_5 = 14.5; // .chat .menu div .sysdlg .sb .fabmenu .mi
  static const double s15 = 15; // .search .row .srow .fab .composer .ph .flist .navitem
  static const double s15_5 = 15.5; // .t (card title)
  static const double s18 = 18; // .appbar .tt title, .prev h2, P8 sheet title
  static const double s20 = 20; // .stat b, .sysdlg h4, T5 detail title
  static const double s22 = 22; // .appbar h2, .sheet h3, .dialog h3, tablet page titles
  static const double s24 = 24; // P0 welcome, T1 "Sessions", .prev h1
  static const double s26 = 26; // .ring .rv b
  static const double s40 = 40; // .logo letter
}

/// Line heights that the mockup sets explicitly (CSS `line-height`).
/// Anything not listed uses the font's normal line height (do not set height).
abstract final class PdLineHeight {
  static const double chat = 1.5; // .chat
  static const double preview = 1.4; // .pv, .offcard .rt, .note
  static const double rowSub = 1.35; // .srow .rs
  static const double code = 1.65; // .code
  static const double markdownPreview = 1.6; // .prev
  static const double hero = 1.5; // P0 subtitle
  static const double note2 = 1.45; // .note2
  static const double settingsHelp = 1.4; // P9 help text
  static const double dialogTitle = 1.35; // .sysdlg h4
}

/// Spacing scale (every padding/margin/gap value found in the mockup CSS).
abstract final class PdSpace {
  static const double s1 = 1;
  static const double s2 = 2;
  static const double s3 = 3;
  static const double s4 = 4;
  static const double s5 = 5;
  static const double s6 = 6;
  static const double s8 = 8;
  static const double s9 = 9;
  static const double s10 = 10;
  static const double s12 = 12;
  static const double s14 = 14;
  static const double s16 = 16;
  static const double s18 = 18;
  static const double s20 = 20;
  static const double s22 = 22;
  static const double s24 = 24;
  static const double s26 = 26;
  static const double s28 = 28;
  static const double s30 = 30;
}

/// Corner radii found in the mockup CSS.
abstract final class PdRadius {
  static const double r2 = 2; // .prog .bar i .gesture i .slider
  static const double r3 = 3; // .minibar .rz i .th .pv2 i
  static const double r4 = 4; // .bar .pv code .check .ext
  static const double r5 = 5; // .badge
  static const double r6 = 6; // .menu .pick
  static const double r8 = 8; // .chip .attach span .tree .inp .finp .kbd .sic .th .pv2
  static const double r10 = 10; // .tool .ttab top .note .tabopt .strip
  static const double r12 = 12; // .stat div .act div .note2 .ptab
  static const double r14 = 14; // .th .legend2 div .mini-chip .rail .ri (v5)
  static const double r16 = 16; // .card .mcard .fab .offcard .sendbar .fabmenu .mi .tabopt
  static const double r18 = 18; // .toast .tile div .ububble
  static const double r20 = 20; // .av .seg .row .ic
  static const double r22 = 22; // .composer .ib
  static const double r24 = 24; // .search .full .btn
  static const double r26 = 26; // .navitem .logo tablet bezel
  static const double r28 = 28; // .sheet top corners .dialog .sysdlg
  static const double r34 = 34; // phone bezel
  static const double pill = 999; // use for fully rounded pills (height / 2)
}

/// Fixed component sizes from the mockup CSS.
abstract final class PdSize {
  // device frame (golden harness only)
  static const double phoneWidth = 360;
  static const double phoneHeight = 760;
  static const double phoneBezel = 8;
  static const double tabletWidth = 1180;
  static const double tabletHeight = 720;
  static const double tabletBezel = 10;
  static const double statusBar = 30; // .status
  static const double gestureBar = 18; // .gesture

  // phone chrome
  static const double appBar = 60; // .appbar
  static const double iconButton = 44; // .ib
  static const double iconButtonIcon = 22; // .ib svg
  static const double search = 48; // .search
  static const double filterButton = 36; // .search .fb
  static const double chip = 32; // .chip
  static const double chipIcon = 16; // .chip svg
  static const double dot = 8; // .d
  static const double avatar = 40; // .av
  static const double avatarIcon = 20; // .av svg
  static const double avatarStatus = 14; // .av .st
  static const double button = 36; // .btn
  static const double buttonSmall = 32; // .btn.sm
  static const double buttonFull = 48; // .full .btn
  static const double fab = 56; // .fab
  static const double navBar = 80; // .nav
  static const double navItemWidth = 96; // .nav a
  static const double navPillWidth = 64; // .nav .pill
  static const double navPillHeight = 32;
  static const double navBadge = 16; // .bdg
  static const double sheetHandleWidth = 32; // .handle
  static const double sheetHandleHeight = 4;
  static const double rowIcon = 40; // .row .ic
  static const double radio = 20; // .radio .check
  static const double segment = 40; // .seg div
  static const double sessionTab = 30; // .tab
  static const double composerButton = 36; // .composer .cb / .model
  static const double menuWidth = 230; // .menu
  static const double menuItem = 44; // .menu div
  static const double progress = 4; // .prog
  static const double meterBar = 8; // .bar
  static const double minibarWidth = 54; // .minibar
  static const double minibarHeight = 6;
  static const double ring = 124; // .ring
  static const double ringStroke = 11;
  static const double ringSmall = 84; // .ring.sm
  static const double ringSmallStroke = 10;
  static const double tile = 60; // .tile div
  static const double treeRow = 38; // .tree div
  static const double fileRow = 52; // .flist .fr
  static const double fileTab = 38; // .ftab
  static const double settingsRowMin = 56; // .srow
  static const double switchWidth = 52; // .sw
  static const double switchHeight = 32;
  static const double processValueWidth = 54; // .proc .v
  static const double sysDialogButton = 44; // .sysdlg .sb
  static const double logo = 84; // .logo
  static const double fabMenuItem = 48; // .fabmenu .mi

  // tablet chrome (v5 / v5b)
  static const double railWidth = 68; // .rail (v5b)
  static const double railItemWidth = 64; // .rail .ri
  static const double railItemHeight = 52;
  static const double railPillWidth = 44; // .rail .ri .pill
  static const double railPillHeight = 30;
  static const double railIcon = 21;
  static const double folderBar = 54; // .fbar
  static const double folderTab = 42; // .ptab
  static const double folderBarButton = 40; // .fbar .ti
  static const double tabStrip = 44; // .stabs
  static const double sessionIcon = 24; // .sic
  static const double tabClose = 22; // .stab .x
  static const double paneHeader = 40; // .phead
  static const double editorToolbar = 46; // .etb
  static const double findBar = 46; // .findbar
  static const double toolbarButton = 34; // .tb
  static const double resizer = 12; // .rz
  static const double resizerGrip = 40; // .rz i height (width 6)
  static const double sendBar = 52; // .sendbar
  static const double navItem = 52; // .navitem (tablet settings)
  static const double dialogWidth = 460; // .dialog (T2 uses 580)
  static const double twoPaneLeft = 340; // .twopane .lp (T6 uses 290)
  static const double sidePanel = 280; // .side
  static const double toastWidth = 360; // T3e .toast
}

/// Font families. The app uses the platform font (Roboto on Android, SF on
/// iOS) and the platform monospace. Nothing is bundled. Golden tests load
/// Roboto / Roboto Mono from test/fonts under the family names below.
abstract final class PdFonts {
  /// Platform UI font: San Francisco on iOS/macOS (Flutter's
  /// 'CupertinoSystemText' alias), Roboto elsewhere (system font on Android,
  /// loaded from test/fonts in golden tests).
  static String get sans =>
      (defaultTargetPlatform == TargetPlatform.iOS ||
              defaultTargetPlatform == TargetPlatform.macOS)
          ? 'CupertinoSystemText'
          : 'Roboto';

  /// Platform monospace: Menlo on iOS/macOS, the system "monospace" elsewhere.
  static String get mono =>
      (defaultTargetPlatform == TargetPlatform.iOS ||
              defaultTargetPlatform == TargetPlatform.macOS)
          ? 'Menlo'
          : 'monospace';

  /// Fallbacks for [mono]. 'RobotoMono' is only present in golden tests.
  static const List<String> monoFallback = ['Menlo', 'monospace', 'RobotoMono'];

  /// Emoji fallback for [sans] (chat tables show ✅ 🔄 ⏳). The platforms find
  /// their emoji font anyway; naming it lets golden tests, which have no
  /// automatic font fallback, draw emoji too (test/support/fonts.dart loads
  /// Apple Color Emoji when the machine has it).
  ///
  /// Empty on iOS/macOS: there a named 'Apple Color Emoji' fallback behind
  /// 'CupertinoSystemText' draws every space with the emoji font's wide
  /// space ("Add   a   computer"), and the system finds emoji by itself.
  static List<String> get sansFallback =>
      (defaultTargetPlatform == TargetPlatform.iOS ||
              defaultTargetPlatform == TargetPlatform.macOS)
          ? const <String>[]
          : const ['Apple Color Emoji', 'Noto Color Emoji'];
}

/// Text styles named after the CSS rules they come from. Colours default to
/// --text; pass `.copyWith(color: ...)` for muted/faint variants.
///
/// All styles use letterSpacing 0 (CSS default) and even leading distribution
/// (CSS puts half the leading above and half below the line).
abstract final class PdText {
  static TextStyle _s(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color color = PdColors.text,
    double? height,
    double letterSpacing = 0,
    bool mono = false,
  }) =>
      TextStyle(
        fontFamily: mono ? PdFonts.mono : PdFonts.sans,
        fontFamilyFallback: mono ? PdFonts.monoFallback : PdFonts.sansFallback,
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
        letterSpacing: letterSpacing,
        leadingDistribution: TextLeadingDistribution.even,
        decoration: TextDecoration.none,
        textBaseline: TextBaseline.alphabetic,
      );

  /// Base body text (body font-size is not set in the mockup; 15px is the
  /// most common UI size, used by rows/search).
  static TextStyle get body => _s(PdFontSize.s15);

  // status bar (frame) -----------------------------------------------------
  static TextStyle get statusBar => _s(PdFontSize.s12_5);

  // app bar ----------------------------------------------------------------
  static TextStyle get appBarTitle => _s(PdFontSize.s22); // .appbar h2
  static TextStyle get appBarTitleSmall => _s(PdFontSize.s18); // .appbar .tt div:first-child
  static TextStyle get appBarSubtitle =>
      _s(PdFontSize.s12_5, color: PdColors.muted); // .appbar .tt div:last-child

  // search / chips -----------------------------------------------------------
  static TextStyle get search => _s(PdFontSize.s15, color: PdColors.muted);
  static TextStyle get filterButton =>
      _s(PdFontSize.s13_5, weight: FontWeight.w500, color: PdColors.onPc);
  static TextStyle get chip => _s(PdFontSize.s13_5, weight: FontWeight.w500);

  // lists / cards ----------------------------------------------------------
  static TextStyle get section =>
      _s(PdFontSize.s13_5, weight: FontWeight.w600, color: PdColors.primary); // .sec
  static TextStyle get sectionCount =>
      _s(PdFontSize.s13_5, weight: FontWeight.w500, color: PdColors.muted); // .sec .n
  static TextStyle get sectionToggle =>
      _s(PdFontSize.s12_5, weight: FontWeight.w500, color: PdColors.muted); // .sec .tg
  static TextStyle get cardTitle => _s(PdFontSize.s15_5, weight: FontWeight.w500); // .t
  static TextStyle get badge =>
      _s(PdFontSize.s10_5, weight: FontWeight.w700, color: PdColors.onBadge); // .badge
  static TextStyle get where => _s(PdFontSize.s12_5, color: PdColors.muted); // .where
  static TextStyle get preview =>
      _s(PdFontSize.s13_5, height: PdLineHeight.preview); // .pv
  static TextStyle get inlineCode =>
      _s(PdFontSize.s12_5, mono: true); // .pv code, code.k
  static TextStyle get time => _s(PdFontSize.s12, color: PdColors.faint); // .time
  static TextStyle get small => _s(PdFontSize.s12, color: PdColors.muted); // .small

  // buttons ----------------------------------------------------------------
  static TextStyle get button =>
      _s(PdFontSize.s14, weight: FontWeight.w500, color: PdColors.primary); // .btn
  static TextStyle get buttonSmall =>
      _s(PdFontSize.s13, weight: FontWeight.w500, color: PdColors.primary); // .btn.sm
  static TextStyle get buttonFull =>
      _s(PdFontSize.s15, weight: FontWeight.w500, color: PdColors.primary); // .full .btn
  static TextStyle get fab =>
      _s(PdFontSize.s15, weight: FontWeight.w500, color: PdColors.onPc); // .fab

  // navigation -------------------------------------------------------------
  static TextStyle get navLabel =>
      _s(PdFontSize.s12_5, weight: FontWeight.w500, color: PdColors.muted); // .nav a
  static TextStyle get navBadge =>
      _s(PdFontSize.s10_5, weight: FontWeight.w700, color: PdColors.onBadge); // .bdg
  static TextStyle get railLabel => _s(PdFontSize.s10_5, weight: FontWeight.w500); // .rail .rl
  static TextStyle get railBadge =>
      _s(PdFontSize.s10, weight: FontWeight.w700, color: PdColors.onBadge); // .rail .rb

  // sheets / rows ------------------------------------------------------------
  static TextStyle get sheetTitle => _s(PdFontSize.s22); // .sheet h3
  static TextStyle get sheetAction =>
      _s(PdFontSize.s14, weight: FontWeight.w500, color: PdColors.primary); // .sheet h3 .r
  static TextStyle get sheetSub => _s(PdFontSize.s13_5, color: PdColors.muted); // .sheet .sub
  static TextStyle get label => _s(PdFontSize.s12_5,
      weight: FontWeight.w600, color: PdColors.muted, letterSpacing: .3); // .lbl (uppercase the string)
  static TextStyle get row => _s(PdFontSize.s15); // .row
  static TextStyle get rowSub => _s(PdFontSize.s12_5, color: PdColors.muted); // .row .rs
  static TextStyle get segment => _s(PdFontSize.s13_5, weight: FontWeight.w500); // .seg div
  static TextStyle get menuItem => _s(PdFontSize.s14_5); // .menu div

  // chat -------------------------------------------------------------------
  static TextStyle get chat => _s(PdFontSize.s14_5, height: PdLineHeight.chat); // .chat
  static TextStyle get userTime => _s(PdFontSize.s12, color: PdColors.faint); // .utime
  static TextStyle get tool => _s(PdFontSize.s13); // .tool
  static TextStyle get toolDetail =>
      _s(PdFontSize.s12, color: PdColors.muted, mono: true); // .tool span
  static TextStyle get table => _s(PdFontSize.s13); // table.md
  static TextStyle get meta => _s(PdFontSize.s12, color: PdColors.faint); // .meta
  static TextStyle get composerPlaceholder =>
      _s(PdFontSize.s15, color: PdColors.faint); // .composer .ph
  static TextStyle get composerModel =>
      _s(PdFontSize.s13_5, weight: FontWeight.w600); // .composer .model
  static TextStyle get composerMode =>
      _s(PdFontSize.s13_5, weight: FontWeight.w500); // .composer .model.mode
  static TextStyle get sessionTab => _s(PdFontSize.s12_5, color: PdColors.muted); // .tab

  // meters -----------------------------------------------------------------
  static TextStyle get statValue => _s(PdFontSize.s20, weight: FontWeight.w500); // .stat b
  static TextStyle get statLabel => _s(PdFontSize.s12, color: PdColors.muted); // .stat span
  static TextStyle get meterTitle =>
      _s(PdFontSize.s13, weight: FontWeight.w600, color: PdColors.muted); // .mcard h4
  static TextStyle get ringValue => _s(PdFontSize.s26, weight: FontWeight.w500); // .ring .rv b
  static TextStyle get ringValueSmall =>
      _s(PdFontSize.s18, weight: FontWeight.w500); // .ring.sm .rv b
  static TextStyle get processName => _s(PdFontSize.s12_5, mono: true); // .proc .nm

  // files / code -------------------------------------------------------------
  static TextStyle get tree => _s(PdFontSize.s14); // .tree
  static TextStyle get gitStatus =>
      _s(PdFontSize.s11_5, weight: FontWeight.w700, color: PdColors.warn); // .tree .gs
  static TextStyle get code =>
      _s(PdFontSize.s12_5, height: PdLineHeight.code, mono: true); // .code
  static TextStyle get crumbs => _s(PdFontSize.s13, color: PdColors.muted); // .crumbs
  static TextStyle get fileTab => _s(PdFontSize.s13, color: PdColors.muted); // .ftab

  // settings -----------------------------------------------------------------
  static TextStyle get settingsHeader =>
      _s(PdFontSize.s13_5, weight: FontWeight.w600, color: PdColors.primary); // .set h5
  static TextStyle get settingsRow => _s(PdFontSize.s15); // .srow .rt
  static TextStyle get settingsRowSub => _s(PdFontSize.s12_5,
      color: PdColors.muted, height: PdLineHeight.rowSub); // .srow .rs

  // tablet -------------------------------------------------------------------
  static TextStyle get folderTab => _s(PdFontSize.s13_5, color: PdColors.muted); // .ptab
  static TextStyle get folderTabSub => _s(PdFontSize.s11, color: PdColors.faint); // .ptab small
  static TextStyle get tabStrip => _s(PdFontSize.s13, color: PdColors.muted); // .stab
  static TextStyle get fileTabMono =>
      _s(PdFontSize.s12_5, color: PdColors.muted, mono: true); // .stab.fil
  static TextStyle get extLabel => _s(PdFontSize.s9_5,
      weight: FontWeight.w700, height: 1, letterSpacing: .2, mono: true); // .ext
  static TextStyle get panelHeader => _s(PdFontSize.s12,
      weight: FontWeight.w700, color: PdColors.muted, letterSpacing: .6); // .side h6
  static TextStyle get toolbarButton =>
      _s(PdFontSize.s13, weight: FontWeight.w500, color: PdColors.muted); // .tb
  static TextStyle get navItem => _s(PdFontSize.s15); // .navitem
  static TextStyle get pageTitle => _s(PdFontSize.s22); // tablet page titles
}
