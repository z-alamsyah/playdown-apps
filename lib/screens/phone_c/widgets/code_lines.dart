// Code view with the browser's fractional line pitch.
//
// `.code` is 12.5px / 1.65 = 20.625px per line. Flutter rounds every text
// line to whole pixels (21px), so after 7 lines PdCodeView is 3px lower
// than the reference. This view lays each line out at its own whole-pixel
// row, taken from the fractional position the way Chrome snaps glyphs
// (measured on design/reference/19-P8.png). Colours, gutter and paddings
// are the same as PdCodeView (lib/ui/chrome/code_view.dart).
//
// Owner: phone_c screen builder. Candidate for PdCodeView itself (see the
// phone_c report).

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../data/models.dart';
import '../../../ui/chrome/chrome.dart';

class PcCodeView extends StatelessWidget {
  const PcCodeView({
    super.key,
    required this.lines,
    this.textColor = PdColors.text,
  });

  final List<CodeLine> lines;
  final Color textColor;

  static const double _pitch = PdFontSize.s12_5 * PdLineHeight.code; // 20.625
  static const double _row = 21; // Flutter's rounded line box
  static const double _padTop = 8;

  /// Whole-pixel top of line [i]: Chrome draws the glyphs of a line whose
  /// box starts at y at floor(y + 5.9); Roboto Mono in a 21px box draws them
  /// 6px below the box top.
  static double rowTop(int i) =>
      (_padTop + i * _pitch + 5.9).floorToDouble() - 6;

  @override
  Widget build(BuildContext context) {
    final style = PdText.code.copyWith(color: textColor);
    final height = _padTop * 2 + lines.length * _pitch;
    return SizedBox(
      height: height.ceilToDouble(),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var i = 0; i < lines.length; i++)
            Positioned(
              left: 0,
              right: 0,
              top: rowTop(i),
              height: _row,
              child: Padding(
                // `.code div { padding: 0 12px; white-space: pre }`: a long
                // line runs through the right padding to the screen edge,
                // so only the left padding limits the text.
                padding: const EdgeInsets.only(left: PdSpace.s12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 28,
                      child: Text(
                        lines[i].number?.toString() ?? '',
                        textAlign: TextAlign.right,
                        style: style.copyWith(color: PdColors.faint),
                      ),
                    ),
                    const SizedBox(width: PdSpace.s12),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          style: style,
                          children: [
                            for (final t in lines[i].tokens)
                              TextSpan(
                                text: t.text,
                                style: TextStyle(
                                  color: pdTokenColor(t.kind, textColor),
                                ),
                              ),
                          ],
                        ),
                        style: style,
                        softWrap: false,
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
