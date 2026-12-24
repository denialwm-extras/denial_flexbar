// SPDX-License-Identifier: GPL-3.0-only
/// The measures of the bar for its side, its thickness and its style. They
/// depend on the room and not on the side alone, so a wide bar on the side
/// can use its width.
library;

import 'dart:math';

import 'package:denial_flutter_sdk/panels.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:material_ui/material_ui.dart';

import 'colors.dart';
import 'options.dart';

class BarSpace {
  BarSpace({
    required this.side,
    required this.thickness,
    required this.theme,
    this.style = BarStyle.attached,
    BarColors? colors,
    this.separators = false,
    this.items = systemCorners,
    this.bar = systemCorners,
    this.pixel = 1,
    this.scale = 1,
    this.textScaler = TextScaler.noScaling,
  }) : colors = colors ?? BarColors(theme);

  /// The same bar with larger or smaller content.
  BarSpace scaled(double scale) => scale == this.scale
      ? this
      : BarSpace(
          side: side,
          thickness: thickness,
          theme: theme,
          style: style,
          colors: colors,
          separators: separators,
          items: items,
          bar: bar,
          pixel: pixel,
          scale: scale,
          textScaler: textScaler,
        );

  final PanelEdge side;

  /// All of the room that Denial gives the bar, with the margin.
  final double thickness;
  final BarStyle style;
  final ShellThemeData theme;
  final BarColors colors;
  final bool separators;

  /// The corners of the items and of the bar. One never changes the other.
  final Corners items, bar;

  /// One device pixel.
  final double pixel;
  final TextScaler textScaler;

  /// The size of the text and the icons that somebody chose.
  final double scale;

  bool get horizontal => side.isHorizontal;
  double snap(double value) => (value / pixel).roundToDouble() * pixel;
  double up(double value) => (value / pixel - 1e-6).ceilToDouble() * pixel;

  /// Between the edge of the screen and the bar.
  late final double margin = style.straight
      ? 0
      : snap(marginOf(style, thickness));

  static double marginOf(BarStyle style, double thickness) =>
      style.straight ? 0 : (thickness - 24).clamp(0.0, 8.0);

  /// The bar that can be seen.
  late final double body = thickness - margin;
  bool get small => body < 36;

  /// The size of the text and the icons: larger on a bar that is thicker than
  /// most, and never higher than the item.
  late final double unit = min(
    (item / 40).clamp(1.0, 1.4) * scale,
    (item - 2) / (small ? 16 : 18),
  );

  /// The room of an item across the bar.
  late final double item = snap(min(small ? body - 4 : body - 8, 56));
  late final double inset = snap((body - item) / 2);

  /// From the end of the bar to the first item.
  late final double end = style.straight
      ? (small ? 4 : 8)
      : endRoom(
          max(inset, pixel),
          outer: bodyRadius,
          inner: itemRadius,
          across: inset,
          pixel: pixel,
        );

  /// The room at a round end of [outer], so that it does not cut what is
  /// inside of it with corners of [inner], and [across] from its long side.
  /// This is one rule for the bar, islands, groups and text.
  static double endRoom(
    double least, {
    required double outer,
    double inner = 0,
    required double across,
    double pixel = 1,
  }) {
    final rest = outer - inner;
    if (rest <= across) return least;
    final gap = min(across, max(2.0, across / 2));
    final a = rest - gap, b = rest - across;
    final room = rest - sqrt(max(0, a * a - b * b));
    return max(least, (room / pixel - 1e-6).ceilToDouble() * pixel);
  }

  /// The same inside of an item, for something that is [size] across the bar.
  double itemEnd(double least, double size, [double inner = 0]) => endRoom(
    least,
    outer: itemRadius,
    inner: inner,
    across: max(0, (item - size) / 2),
    pixel: pixel,
  );
  late final double gap = separators ? (small ? 7 : 9) : (small ? 2 : 4);

  /// At the ends of a background that more than one item shares.
  double get groupPad => horizontal ? 3 : 2;
  late final double itemRadius = min(item / 2, switch (items.shape) {
    CornerShape.system => theme.scaledRadius(14),
    CornerShape.pill || CornerShape.circle => item / 2,
    CornerShape.square => 0,
    CornerShape.soft => softItem * unit,
    CornerShape.rounded => items.radius * unit,
  });

  /// The corners of a floating bar or of an island.
  late final double bodyRadius = min(body / 2, switch (bar.shape) {
    CornerShape.system => theme.outerRadius(19),
    CornerShape.pill || CornerShape.circle => body / 2,
    CornerShape.square => 0,
    CornerShape.soft => softBar,
    CornerShape.rounded => bar.radius,
  });

  /// The largest curve between an attached bar and the desktop.
  static const mostHug = 48.0;

  /// The curve between a bar of this [thickness] and the desktop.
  static double hugOf(
    BarStyle style,
    Corners bar,
    ShellThemeData theme,
    double thickness,
  ) => style != BarStyle.attached
      ? 0
      : min(min(mostHug, thickness), switch (bar.shape) {
          CornerShape.system => theme.outerRadius(19),
          CornerShape.pill || CornerShape.circle => mostHug,
          CornerShape.square => 0,
          CornerShape.soft => softBar,
          CornerShape.rounded => bar.radius,
        });

  /// Where the items are across the bar, from its upper or left edge.
  double get itemStart => switch (side) {
    PanelEdge.top || PanelEdge.left || PanelEdge.hidden => margin + inset,
    PanelEdge.bottom || PanelEdge.right => body - inset - item,
  };

  /// The same for the bar.
  double get bodyStart => switch (side) {
    PanelEdge.top || PanelEdge.left || PanelEdge.hidden => margin,
    PanelEdge.bottom || PanelEdge.right => 0,
  };

  /// A box along the bar, [across] it.
  Rect rect(double offset, double size, {required bool ofItem}) {
    final from = ofItem ? itemStart : bodyStart, depth = ofItem ? item : body;
    return horizontal
        ? Rect.fromLTWH(offset, from, size, depth)
        : Rect.fromLTWH(from, offset, depth, size);
  }

  /// The empty room around the items across the bar.
  late final EdgeInsets around = horizontal
      ? EdgeInsets.only(top: itemStart, bottom: thickness - itemStart - item)
      : EdgeInsets.only(left: itemStart, right: thickness - itemStart - item);

  late final double icon = ((small ? 16 : 18) * unit).roundToDouble();
  late final double bigIcon = ((small ? 17 : 19) * unit).roundToDouble();

  TextStyle text(double size, {FontWeight? weight, Color? color}) =>
      theme.text.systemBarValue.copyWith(
        fontSize: (size * unit).roundToDouble(),
        fontWeight: weight ?? FontWeight.w400,
        color: color ?? colors.text,
        height: 1.15,
        letterSpacing: 0,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
  late final TextStyle value = fit('100', text(small ? 12 : 13));
  late final TextStyle caption = text(small ? 11 : 12, color: colors.dim);

  /// Whether [text] has room across an upright bar, in the font in use.
  bool fits(String text, TextStyle style) =>
      horizontal || measure(text, style).width <= item - 2;

  /// The last resort of an upright bar: the text gets smaller until [widest]
  /// is not cut.
  TextStyle fit(String widest, TextStyle style) {
    var fitting = style;
    while (fitting.fontSize! > _smallest && !fits(widest, fitting)) {
      fitting = fitting.copyWith(fontSize: fitting.fontSize! - 1);
    }
    return fitting;
  }

  static const _smallest = 4.0;

  Size measure(String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final size = painter.size;
    painter.dispose();
    return Size(size.width.ceilToDouble(), size.height.ceilToDouble());
  }

  double widest(Iterable<String> lines, TextStyle style) =>
      lines.fold(0, (w, line) => max(w, measure(line, style).width));

  double widestHeight(Iterable<String> lines, TextStyle style) =>
      lines.fold(0, (h, line) => max(h, measure(line, style).height));

  /// How far the line around bare content reaches.
  static const edge = 1.25;
}
