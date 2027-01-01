// Repaints the whole app after the palette changed (SET-3).
//
// `PdColors.*` are `const` [PdThemeColor]s, so most widgets that use them
// are `const` too and are never rebuilt on their own; render objects also
// keep what they built from a colour:
//   - every element is marked to rebuild (styles made in build, such as
//     `PdColors.primary.withValues(alpha: .5)`, are made again);
//   - text keeps its laid-out paragraph with the old colours: each
//     RenderParagraph / RenderEditable gets its text set again, which drops
//     the paragraph;
//   - a BoxDecoration's painter caches its background Paint: each
//     RenderDecoratedBox gets its decoration set again, which drops the
//     painter; the rows of a RenderTable the same;
//   - the rest of the render tree is marked for layout, paint and
//     compositing, as hot reload does.
// Widget and element state (scroll positions, text fields, routes) is kept.
//
// Owner: W5-B (settings + theme).

import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Rebuilds and repaints everything so `const` themed colours show the
/// active palette. Safe to call at any time (it defers itself out of a
/// frame); does nothing before the first frame.
void refreshThemedColors() {
  final binding = WidgetsBinding.instance;
  if (binding.schedulerPhase != SchedulerPhase.idle) {
    // Mid-frame (a listener fired during build): run once the frame is done.
    scheduleMicrotask(refreshThemedColors);
    return;
  }

  // 1. Elements: build again (const widgets included).
  final root = binding.rootElement;
  if (root == null) return;
  void mark(Element e) {
    e.markNeedsBuild();
    e.visitChildren(mark);
  }

  mark(root);

  // 2. Render objects: drop what was built from the old colours, then lay
  //    out and paint again.
  void bump(RenderObject r) {
    if (r is RenderDecoratedBox) {
      final d = r.decoration;
      r.decoration = const _NoDecoration();
      r.decoration = d;
    } else if (r is RenderTable) {
      // The same for the stripes of a table: a new list drops their painters.
      final d = r.rowDecorations;
      r.rowDecorations = null;
      r.rowDecorations = d.isEmpty ? null : d;
    } else if (r is RenderParagraph) {
      final t = r.text;
      r.text = _blank;
      r.text = t;
    } else if (r is RenderEditable) {
      final t = r.text;
      if (t != null) {
        r.text = _blank;
        r.text = t;
      }
    }
    r.visitChildren(bump);
  }

  for (final view in binding.renderViews) {
    bump(view);
    view.reassemble();
  }
  binding.scheduleFrame();
}

/// Text that differs from any real text, so setting it and then the real
/// text again drops the laid-out paragraph.
const _blank = TextSpan(text: '\u200b');

/// A decoration that is never equal to a real one (so setting it drops the
/// box's cached painter) and paints nothing.
class _NoDecoration extends Decoration {
  const _NoDecoration();

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _NoPainter(onChanged);
}

class _NoPainter extends BoxPainter {
  _NoPainter(super.onChanged);

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {}
}
