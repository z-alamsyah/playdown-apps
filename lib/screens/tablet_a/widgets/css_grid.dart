// Two-column grid that sizes its columns like CSS
// `grid-template-columns: 1fr 1fr` (T5 project cards).
//
// Why: `1fr` is `minmax(auto, 1fr)`, so a column whose widest card has a
// min-content width above half the row grows to that width and the other
// column takes the rest. In T5 the api-gateway card (nowrap mono path + Open
// button) makes the left column 354px and the right 348px. Rows stretch to
// their tallest card (CSS grid `align-items: stretch`).
//
// Owner: tablet_a screen builder.

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

class TaCssGrid2 extends MultiChildRenderObjectWidget {
  const TaCssGrid2({
    super.key,
    required super.children,
    this.columnGap = 10,
    this.rowGap = 10,
    this.minContent = false,
  });

  final double columnGap;
  final double rowGap;

  /// Grow a column to its widest child's min-intrinsic width (CSS
  /// min-content). Off = two equal columns. Only turn on for children whose
  /// intrinsics are cheap and defined (no LayoutBuilder inside).
  final bool minContent;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCssGrid2(columnGap, rowGap, minContent);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderCssGrid2)
      ..columnGap = columnGap
      ..rowGap = rowGap
      ..minContent = minContent;
  }
}

class _GridParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderCssGrid2 extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _GridParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _GridParentData> {
  _RenderCssGrid2(this._columnGap, this._rowGap, this._minContent);

  double _columnGap;
  set columnGap(double v) {
    if (v == _columnGap) return;
    _columnGap = v;
    markNeedsLayout();
  }

  double _rowGap;
  set rowGap(double v) {
    if (v == _rowGap) return;
    _rowGap = v;
    markNeedsLayout();
  }

  bool _minContent;
  set minContent(bool v) {
    if (v == _minContent) return;
    _minContent = v;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _GridParentData) child.parentData = _GridParentData();
  }

  List<RenderBox> get _children {
    final out = <RenderBox>[];
    var c = firstChild;
    while (c != null) {
      out.add(c);
      c = childAfter(c);
    }
    return out;
  }

  (double, double) _columns(double width) {
    final total = math.max(0.0, width - _columnGap);
    var c0 = total / 2;
    if (!_minContent) return (c0, total - c0);
    final kids = _children;
    var min0 = 0.0;
    var min1 = 0.0;
    for (var i = 0; i < kids.length; i++) {
      final m = kids[i].getMinIntrinsicWidth(double.infinity);
      if (i.isEven) {
        min0 = math.max(min0, m);
      } else {
        min1 = math.max(min1, m);
      }
    }
    if (min0 > c0) {
      c0 = math.min(min0, total - math.min(min1, total / 2));
    } else if (min1 > total - c0) {
      c0 = math.max(total - min1, math.min(min0, total / 2));
    }
    return (c0, total - c0);
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final (c0, c1) = _columns(width);
    final kids = _children;
    var y = 0.0;
    for (var i = 0; i < kids.length; i += 2) {
      if (i > 0) y += _rowGap;
      final row = [kids[i], if (i + 1 < kids.length) kids[i + 1]];
      var h = 0.0;
      for (var j = 0; j < row.length; j++) {
        final w = j == 0 ? c0 : c1;
        row[j].layout(BoxConstraints.tightFor(width: w), parentUsesSize: true);
        h = math.max(h, row[j].size.height);
      }
      for (var j = 0; j < row.length; j++) {
        final w = j == 0 ? c0 : c1;
        row[j].layout(BoxConstraints.tightFor(width: w, height: h), parentUsesSize: true);
        (row[j].parentData! as _GridParentData).offset = Offset(j == 0 ? 0 : c0 + _columnGap, y);
      }
      y += h;
    }
    size = constraints.constrain(Size(width, y));
  }

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// CSS `white-space: nowrap`: reports its max-intrinsic width as its
/// min-intrinsic width, so a [TaCssGrid2] column cannot shrink below the
/// full single-line width of this subtree.
class TaNoWrap extends SingleChildRenderObjectWidget {
  const TaNoWrap({super.key, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderNoWrap();
}

class _RenderNoWrap extends RenderProxyBox {
  @override
  double computeMinIntrinsicWidth(double height) => child?.getMaxIntrinsicWidth(height) ?? 0;
}
