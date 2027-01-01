import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Columns of equal width; each child goes into the column that is shortest so far. Uses the space of a large
/// screen better than dealing the cards out in turn. Needs a bounded width and takes the height it needs.
class Masonry extends MultiChildRenderObjectWidget {
  final int columns;
  final double gap;
  const Masonry({super.key, required this.columns, this.gap = 12, super.children}) : assert(columns > 0);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMasonry(columns, gap);

  @override
  void updateRenderObject(BuildContext context, covariant RenderObject renderObject) => (renderObject as _RenderMasonry)
    ..columns = columns
    ..gap = gap;
}

class _MasonryParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderMasonry extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _MasonryParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _MasonryParentData> {
  _RenderMasonry(this._columns, this._gap);

  int _columns;
  set columns(int value) {
    if (value == _columns) return;
    _columns = value;
    markNeedsLayout();
  }

  double _gap;
  set gap(double value) {
    if (value == _gap) return;
    _gap = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _MasonryParentData) child.parentData = _MasonryParentData();
  }

  @override
  void performLayout() {
    final width = (constraints.maxWidth - _gap * (_columns - 1)) / _columns;
    final heights = List<double>.filled(_columns, 0);
    for (var child = firstChild; child != null; child = childAfter(child)) {
      child.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
      if (child.size.height == 0) continue; // e.g. the house card without a house: no gap for nothing
      var column = 0;
      for (var c = 1; c < _columns; c++) {
        if (heights[c] < heights[column]) column = c;
      }
      final top = heights[column] == 0 ? 0.0 : heights[column] + _gap;
      (child.parentData! as _MasonryParentData).offset = Offset(column * (width + _gap), top);
      heights[column] = top + child.size.height;
    }
    size = constraints.constrain(Size(constraints.maxWidth, heights.reduce(math.max)));
  }

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
