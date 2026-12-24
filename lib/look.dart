// SPDX-License-Identifier: GPL-3.0-only
/// The small pieces that every item is drawn with.
library;

import 'package:denial_flutter_sdk/panels.dart';
import 'package:material_ui/material_ui.dart';

import 'fused_shape.dart';
import 'smooth.dart';
import 'space.dart';

/// Text on the bar. It never wraps and never leaves its box.
class BarText extends StatelessWidget {
  const BarText(
    this.text,
    this.space,
    this.style, {
    super.key,
    this.width,
    this.edge = true,
  });
  final String text;
  final BarSpace space;
  final TextStyle style;
  final double? width;

  /// Whether the text stands on the wallpaper when the bar has no background.
  final bool edge;

  @override
  Widget build(BuildContext context) {
    Widget draw(TextStyle style) => Text(
      text,
      style: style,
      textScaler: space.textScaler,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
    );
    final around = edge ? edgePaint(space) : null;
    final line = around == null
        ? draw(style)
        : Stack(
            children: [
              ExcludeSemantics(child: draw(style.copyWith(foreground: around))),
              draw(style),
            ],
          );
    return width == null ? line : SizedBox(width: width, child: line);
  }
}

/// The line around glyphs without a background, or null when they need none.
Paint? edgePaint(BarSpace space) => switch (space.colors.edge) {
  final color? =>
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * BarSpace.edge
      ..strokeJoin = StrokeJoin.round
      ..color = color,
  null => null,
};

class BarIcon extends StatelessWidget {
  const BarIcon(this.icon, this.space, {super.key, this.size, this.color});
  final IconData icon;
  final BarSpace space;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final size = this.size ?? space.icon;
    final around = edgePaint(space);
    final mark = Icon(icon, size: size, color: color ?? space.colors.text);
    if (around == null) return mark;
    return Stack(
      alignment: Alignment.center,
      children: [
        ExcludeSemantics(
          child: Text.rich(
            TextSpan(text: String.fromCharCode(icon.codePoint)),
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              inherit: false,
              fontFamily: icon.fontFamily,
              package: icon.fontPackage,
              fontSize: size,
              height: 1,
              leadingDistribution: TextLeadingDistribution.even,
              foreground: around,
            ),
          ),
        ),
        mark,
      ],
    );
  }
}

/// A dot, a line or a ring that is content itself, with the same thin line
/// around it as the text.
class BarShape extends StatelessWidget {
  const BarShape(
    this.space, {
    super.key,
    required this.radius,
    this.color,
    this.ring,
    this.ringWidth = 1.5,
    this.child,
  });
  final BarSpace space;
  final double radius, ringWidth;
  final Color? color, ring;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final edge = space.colors.edge, ring = this.ring;
    final shape = DecoratedBox(
      decoration: SmoothBox(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        border: ring == null ? null : Border.all(color: ring, width: ringWidth),
      ),
      child: child,
    );
    if (edge == null) return shape;
    const by = BarSpace.edge;
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.passthrough,
      children: [
        Positioned(
          left: -by,
          top: -by,
          right: -by,
          bottom: -by,
          child: DecoratedBox(
            decoration: SmoothBox(
              color: color == null ? null : edge,
              borderRadius: BorderRadius.circular(radius + by),
              border: color != null
                  ? null
                  : Border.all(color: edge, width: ringWidth + 2 * by),
            ),
          ),
        ),
        shape,
      ],
    );
  }
}

/// What is behind an item, and the ring that shows the keyboard focus. Without
/// a background, a line at the inner side of the item shows its state.
class ItemFrame extends StatelessWidget {
  const ItemFrame({
    super.key,
    required this.space,
    required this.child,
    this.group = false,
    this.hovered = false,
    this.open = false,
    this.focused = false,
    this.corners,
  });

  final BarSpace space;
  final Widget child;

  /// The corners, when they are not the ones of an item.
  final double? corners;
  double get radius => corners ?? space.itemRadius;

  /// Whether this item has a background at rest.
  final bool group;
  final bool hovered, open, focused;

  @override
  Widget build(BuildContext context) {
    final colors = space.colors;
    if (colors.bare) return _bare(child);
    return DecoratedBox(
      decoration: SmoothBox(
        borderRadius: BorderRadius.circular(radius),
        color: colors.fill(
          open
              ? colors.open
              : hovered
              ? colors.hover
              : null,
          group: group,
        ),
        border: focused ? Border.all(color: colors.ink, width: 1.5) : null,
      ),
      child: child,
    );
  }

  Widget _bare(Widget child) {
    if (!open && !hovered && !focused) return child;
    final colors = space.colors;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        if (focused)
          Positioned.fill(
            child: IgnorePointer(
              child: BarShape(space, radius: radius, ring: colors.text),
            ),
          ),
        if (open || hovered)
          Positioned.fill(
            child: IgnorePointer(
              child: Align(
                alignment: innerEdge(space),
                child: LayoutBuilder(
                  builder: (context, box) {
                    final length = space.snap(
                      open
                          ? (space.horizontal ? box.maxWidth : box.maxHeight) *
                                0.8
                          : 16,
                    );
                    final width = space.snap(open ? 3 : 2);
                    return SizedBox(
                      width: space.horizontal ? length : width,
                      height: space.horizontal ? width : length,
                      child: BarShape(
                        space,
                        radius: width / 2,
                        color: open ? colors.accent : colors.text,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The side of an item toward the desktop.
Alignment innerEdge(BarSpace space) => switch (space.side) {
  PanelEdge.top || PanelEdge.hidden => Alignment.bottomCenter,
  PanelEdge.bottom => Alignment.topCenter,
  PanelEdge.left => Alignment.centerRight,
  PanelEdge.right => Alignment.centerLeft,
};

/// A value from 0 to 1 as a line along the bar, on its track. When [sideways]
/// it goes from left to right on any bar.
class LevelLine extends StatelessWidget {
  const LevelLine({
    super.key,
    required this.space,
    required this.value,
    this.thickness = 4,
    this.color,
    this.sideways = false,
    this.knob = false,
  });
  final BarSpace space;
  final bool sideways;

  /// Shows a round handle at the value.
  final bool knob;
  final double value, thickness;
  final Color? color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _LevelPainter(
      value.isFinite ? value.clamp(0.0, 1.0) : 0,
      thickness,
      color ?? space.colors.ink,
      space.colors.track,
      sideways || space.horizontal,
      space.pixel,
      knob,
      space.colors.edge,
    ),
  );
}

class _LevelPainter extends CustomPainter {
  _LevelPainter(
    this.value,
    this.thickness,
    this.color,
    this.track,
    this.horizontal,
    this.pixel,
    this.knob,
    this.edge,
  );
  final double value, thickness, pixel;
  final Color color, track;
  final Color? edge;
  final bool horizontal, knob;

  @override
  void paint(Canvas canvas, Size size) {
    Rect part(double share) => horizontal
        ? Rect.fromLTWH(
            0,
            (size.height - thickness) / 2,
            size.width * share,
            thickness,
          )
        : Rect.fromLTWH(
            (size.width - thickness) / 2,
            size.height * (1 - share),
            thickness,
            size.height * share,
          );
    final round = Radius.circular(thickness / 2);
    final center = horizontal
        ? Offset(size.width * value, size.height / 2)
        : Offset(size.width / 2, size.height * (1 - value));
    void handle(double radius, Color color) => paintSmooth(
      canvas,
      RRect.fromRectAndRadius(
        Rect.fromCircle(center: center, radius: radius),
        Radius.circular(radius),
      ),
      color,
      pixel,
    );
    final edge = this.edge;
    if (edge != null) {
      const by = BarSpace.edge;
      final around = Radius.circular(thickness / 2 + by);
      paintSmooth(
        canvas,
        RRect.fromRectAndRadius(part(1).inflate(by), around),
        edge,
        pixel,
      );
      if (knob) handle(thickness + 1 + by, edge);
    }
    paintSmooth(canvas, RRect.fromRectAndRadius(part(1), round), track, pixel);
    if (value * (horizontal ? size.width : size.height) >= pixel) {
      final box = RRect.fromRectAndRadius(part(value), round);
      paintSmooth(canvas, box.scaleRadii(), color, pixel);
    }
    if (knob) handle(thickness + 1, color);
  }

  @override
  bool shouldRepaint(_LevelPainter old) =>
      old.value != value ||
      old.color != color ||
      old.track != track ||
      old.thickness != thickness ||
      old.horizontal != horizontal ||
      old.knob != knob ||
      old.edge != edge ||
      old.pixel != pixel;
}

/// The last readings, from 0 to 1, with the newest one at the right. A short
/// history leaves the left side free, and one reading alone is not a graph.
class Graph extends StatelessWidget {
  const Graph({
    super.key,
    required this.history,
    required this.capacity,
    required this.color,
    required this.size,
    this.fill,
    this.edge,
  });

  /// Around the line when nothing is behind it.
  final Color? edge;
  final List<double> history;

  /// How many readings fill the whole width.
  final int capacity;
  final Color color;
  final Color? fill;
  final Size size;

  static bool worthShowing(List<double> history) => history.length >= 2;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: size,
      painter: _GraphPainter(
        history,
        capacity,
        color,
        fill,
        edge,
        1 / MediaQuery.devicePixelRatioOf(context),
      ),
    ),
  );
}

class _GraphPainter extends CustomPainter {
  _GraphPainter(
    this.history,
    this.capacity,
    this.color,
    this.fill,
    this.edge,
    this.pixel,
  );
  final List<double> history;
  final int capacity;
  final Color color;
  final Color? fill, edge;
  final double pixel;

  @override
  void paint(Canvas canvas, Size size) {
    if (!Graph.worthShowing(history)) return;
    final step = size.width / (capacity - 1);
    final from = history.length > capacity ? history.length - capacity : 0;
    final shown = history.sublist(from);
    final line = [
      for (final (i, value) in shown.indexed)
        Offset(
          size.width - (shown.length - 1 - i) * step,
          1.5 +
              (1 - (value.isFinite ? value.clamp(0.0, 1.0) : 0)) *
                  (size.height - 3),
        ),
    ];
    if (edge case final edge?) {
      paintSmoothLine(canvas, line, 1.5 + 2 * BarSpace.edge, edge, pixel);
    }
    paintSmoothLine(
      canvas,
      line,
      1.5,
      color,
      pixel,
      under: fill,
      floor: size.height,
    );
  }

  @override
  bool shouldRepaint(_GraphPainter old) =>
      !identical(old.history, history) ||
      old.color != color ||
      old.fill != fill ||
      old.edge != edge ||
      old.pixel != pixel;
}
