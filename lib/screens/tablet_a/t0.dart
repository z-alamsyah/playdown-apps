// T0 · Tab styles legend (sessions vs files)
// Owner: tablet_a screen builder. Reference: design/reference/21-T0.png
// Not a route and not a device screen: the 1180x363 legend panel from the
// mockup, reachable in debug builds through /gallery/T0. Release builds show
// nothing here.
//
// Mockup CSS: panel (--elev, radius 24, padding 20), .legend2 (4 columns,
// gap 12; cells --bg, 1px --border, radius 14, padding 12, 12.5px muted,
// line-height 1.45; .stabs height 40 + 8 below), .tabopt (border #2f6f3a,
// radius 16, padding 14px 16px), .pick, .fbar + .stabs in a 10px-radius box.

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../data/mock/fixtures.dart';
import '../../data/models.dart';
import '../../ui/chrome/chrome.dart';
import 'mock_extra.dart';

class T0Screen extends StatelessWidget {
  const T0Screen({super.key});

  static const _chosenBorder = Color(0xFF2F6F3A); // .tabopt border-color (inline)

  @override
  Widget build(BuildContext context) {
    if (!kDebugMode) return const ColoredBox(color: PdColors.page, child: SizedBox.expand());
    return ColoredBox(
      color: PdColors.page,
      child: Align(
        alignment: Alignment.topCenter,
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: PdSize.tabletWidth),
            child: Container(
              padding: const EdgeInsets.all(PdSpace.s20),
              decoration: BoxDecoration(color: PdColors.elev, borderRadius: BorderRadius.circular(24)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < Mock.tabsT0Legend.length; i++) ...[
                          if (i > 0) const SizedBox(width: PdSpace.s12),
                          Expanded(
                            child: _LegendCell(
                              tab: Mock.tabsT0Legend[i],
                              title: TabletAMock.t0Legend[i].$1,
                              body: TabletAMock.t0Legend[i].$2,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: PdSpace.s16),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: PdSpace.s16, vertical: PdSpace.s14),
                    decoration: BoxDecoration(
                      color: PdColors.bg,
                      border: Border.all(color: _chosenBorder),
                      borderRadius: BorderRadius.circular(PdRadius.r16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const _ChosenHeading(),
                        // h4 is a 17px flex row in Chrome (16 here) + margin 10.
                        const SizedBox(height: PdSpace.s10 + 1),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(PdRadius.r10),
                          child: Container(
                            foregroundDecoration: BoxDecoration(
                              border: Border.all(color: PdColors.border),
                              borderRadius: BorderRadius.circular(PdRadius.r10),
                            ),
                            padding: const EdgeInsets.all(1),
                            child: const Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                PdFolderBar(tabs: Mock.folderTabsT0),
                                PdTabStrip(tabs: Mock.tabsT0Strip, background: PdColors.bg),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Body text with the ✕ / ● drawn as glyph widgets (Roboto has neither).
List<InlineSpan> _glyphSpans(String text, TextStyle style) {
  final out = <InlineSpan>[];
  final buf = StringBuffer();
  void flush() {
    if (buf.isNotEmpty) out.add(TextSpan(text: buf.toString()));
    buf.clear();
  }

  for (final ch in text.characters) {
    if (ch == '✕' || ch == '●') {
      flush();
      final size = style.fontSize!;
      out.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: ch == '✕'
              ? PdCloseGlyph(size: size, color: style.color!)
              : SizedBox(
                  width: size * .8,
                  height: size,
                  child: Center(
                    child: Container(
                      width: size * .62,
                      height: size * .62,
                      decoration: BoxDecoration(color: style.color, shape: BoxShape.circle),
                    ),
                  ),
                ),
        ),
      );
    } else {
      buf.write(ch);
    }
  }
  flush();
  return out;
}

class _LegendCell extends StatelessWidget {
  const _LegendCell({required this.tab, required this.title, required this.body});

  final WorkspaceTab tab;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final text = PdText.body.copyWith(fontSize: PdFontSize.s12_5, color: PdColors.muted, height: 1.45);
    return Container(
      padding: const EdgeInsets.all(PdSpace.s12),
      decoration: BoxDecoration(
        color: PdColors.bg,
        border: Border.all(color: PdColors.border),
        borderRadius: BorderRadius.circular(PdRadius.r14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // .stabs: 40px row; the active underline sits 1px below it.
          SizedBox(height: 41, child: PdWorkspaceTabView(tab: tab)),
          const SizedBox(height: 7),
          Text(
            title,
            style: text.copyWith(fontSize: PdFontSize.s13, fontWeight: FontWeight.w600, color: PdColors.text),
          ),
          const SizedBox(height: PdSpace.s2),
          Text.rich(
            TextSpan(style: text, children: _glyphSpans(body, text)),
            style: text,
          ),
        ],
      ),
    );
  }
}

/// `.tabopt h4`: green "DIPAKAI" pill, title (14px 600) and a muted note,
/// baseline-aligned with 10px gaps.
class _ChosenHeading extends StatelessWidget {
  const _ChosenHeading();

  @override
  Widget build(BuildContext context) {
    final note = PdText.body.copyWith(fontSize: PdFontSize.s12_5, color: PdColors.muted);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
          decoration: BoxDecoration(
            color: PdColors.newGreen,
            borderRadius: BorderRadius.circular(PdRadius.r6),
          ),
          child: Text(
            TabletAMock.t0Pick,
            style: PdText.body.copyWith(
              fontSize: PdFontSize.s11_5,
              fontWeight: FontWeight.w700,
              color: PdColors.onWarn,
            ),
          ),
        ),
        const SizedBox(width: PdSpace.s10),
        Text(
          TabletAMock.t0ChosenTitle,
          style: PdText.body.copyWith(fontSize: PdFontSize.s14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(width: PdSpace.s10),
        Flexible(
          child: Text.rich(
            TextSpan(style: note, children: _glyphSpans(TabletAMock.t0ChosenNote, note)),
            style: note,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
