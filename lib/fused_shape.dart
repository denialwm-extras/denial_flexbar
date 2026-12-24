// SPDX-License-Identifier: GPL-3.0-only
/// Shapes that grow out of a bar on any side of the screen, with even edges.
///
/// Companion of smooth.dart: one mesh, and an edge that fades over one device
/// pixel. The side that touches the bar is cut straight on a whole pixel, so
/// two translucent surfaces meet without a gap and without a darker overlap.
library;

import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import 'smooth.dart' show Shade;

/// The side of the screen the bar is on.
enum BarSide {
  top,
  bottom,
  left,
  right;

  bool get vertical => this == left || this == right;
}

class _Mesh {
  _Mesh(Color c, [this._shade]) : _solid = c.toARGB32();
  final int _solid;
  final Shade? _shade;
  final _p = <double>[];
  final _c = <int>[], _i = <int>[];
  int add(Offset o, {bool faded = false}) {
    _p
      ..add(o.dx)
      ..add(o.dy);
    final color = _shade?.at(o.dx, o.dy) ?? _solid;
    _c.add(faded ? color & 0xffffff : color);
    return _c.length - 1;
  }

  void quad(int a, int b, int c, int d) => _i.addAll([a, b, c, a, c, d]);
  void tri(int a, int b, int c) => _i.addAll([a, b, c]);
  void draw(Canvas canvas) {
    final v = ui.Vertices.raw(
      VertexMode.triangles,
      Float32List.fromList(_p),
      colors: Int32List.fromList(_c),
      indices: Uint16List.fromList(_i),
    );
    canvas.drawVertices(v, BlendMode.dst, Paint());
    v.dispose();
  }
}

int _steps(double r, double pixel) => max(2, (sqrt(r / pixel) * 2.5).ceil());

/// Fills a popup [body] that touches a bar on [side].
///
/// [radius] rounds the far corners; [neck] is the inverse curve next to the
/// bar and is painted outside of [body]. An end that sits on the screen edge
/// is [flushStart] or [flushEnd] and stays square. A [shade] takes the place of
/// the color.
void paintFused(
  Canvas canvas,
  Rect body,
  BarSide side,
  Color color,
  double pixel, {
  double radius = 19,
  double neck = 19,
  bool flushStart = false,
  bool flushEnd = false,
  Shade? shade,
}) {
  if (body.isEmpty || color.a == 0) return;
  final length = side.vertical ? body.height : body.width;
  final depth = side.vertical ? body.width : body.height;
  // A popup that is still opening has less room than its final curves need.
  final f = min(neck, depth / 2), r = min(radius, min(depth - f, length / 2));
  final half = pixel / 2;
  Offset at(double a, double d) => switch (side) {
    BarSide.top => Offset(body.left + a, body.top + d),
    BarSide.bottom => Offset(body.left + a, body.bottom - d),
    BarSide.left => Offset(body.left + d, body.top + a),
    BarSide.right => Offset(body.right - d, body.top + a),
  };
  final nf = _steps(f, pixel), nr = _steps(r, pixel);
  // One end, from the bar outwards: along, deep, and the way out of the shape.
  List<(double, double, double, double)> end(bool flush) => [
    // A flush end keeps the same depth on every row: skewed rows would fill
    // the inside of the opposite curve.
    for (var i = 0; i <= nf; i++)
      if (i / nf * pi / 2 case final t)
        flush
            ? (0, f - f * cos(t), 0, cos(t))
            : (-f + f * sin(t), f - f * cos(t), -sin(t), cos(t)),
    for (var i = 0; i <= nr; i++)
      if (i / nr * pi / 2 case final t)
        flush
            ? (0, depth - r + r * sin(t), 0, sin(t))
            : (r - r * cos(t), depth - r + r * sin(t), -cos(t), sin(t)),
  ];
  final mesh = _Mesh(color, shade);
  final s = end(flushStart), e = end(flushEnd), n = s.length;
  final a1 = <int>[], b1 = <int>[], a2 = <int>[], b2 = <int>[];
  for (var i = 0; i < n; i++) {
    final (a, d, x, y) = s[i];
    final (a_, d_, x_, y_) = e[i];
    a1.add(mesh.add(at(a - x * half, d - y * half)));
    a2.add(mesh.add(at(a + x * half, d + y * half), faded: true));
    b1.add(mesh.add(at(length - a_ + x_ * half, d_ - y_ * half)));
    b2.add(mesh.add(at(length - a_ - x_ * half, d_ + y_ * half), faded: true));
  }
  for (var i = 0; i < n - 1; i++) {
    mesh
      ..quad(a1[i], b1[i], b1[i + 1], a1[i + 1])
      ..quad(a1[i], a1[i + 1], a2[i + 1], a2[i])
      ..quad(b1[i], b1[i + 1], b2[i + 1], b2[i]);
  }
  mesh.quad(a1.last, b1.last, b2.last, a2.last);
  final room = body.inflate(f + pixel);
  canvas
    ..save()
    ..clipRect(switch (side) {
      BarSide.top => Rect.fromLTRB(
        room.left,
        body.top,
        room.right,
        room.bottom,
      ),
      BarSide.bottom => Rect.fromLTRB(
        room.left,
        room.top,
        room.right,
        body.bottom,
      ),
      BarSide.left => Rect.fromLTRB(
        body.left,
        room.top,
        room.right,
        room.bottom,
      ),
      BarSide.right => Rect.fromLTRB(
        room.left,
        room.top,
        body.right,
        room.bottom,
      ),
    }, doAntiAlias: false);
  mesh.draw(canvas);
  canvas.restore();
}

/// Fills the corner between the bar and the screen edge, so that the desktop
/// itself looks rounded. [corner] is that corner; the curve goes to [toward].
void paintHug(
  Canvas canvas,
  Offset corner,
  Offset toward,
  double radius,
  Color color,
  double pixel,
) {
  final n = _steps(radius, pixel), mesh = _Mesh(color), c = mesh.add(corner);
  final mid = corner + toward * radius;
  int? s0, f0;
  for (var i = 0; i <= n; i++) {
    final t = i / n * pi / 2,
        dir = Offset(-toward.dx * cos(t), -toward.dy * sin(t));
    final s = mesh.add(mid + dir * (radius + pixel / 2)),
        f = mesh.add(mid + dir * (radius - pixel / 2), faded: true);
    if (s0 != null) {
      mesh
        ..tri(c, s0, s)
        ..quad(s0, s, f, f0!);
    }
    s0 = s;
    f0 = f;
  }
  final area = Rect.fromPoints(corner, mid);
  canvas
    ..save()
    ..clipRect(area, doAntiAlias: false);
  mesh.draw(canvas);
  canvas.restore();
}

/// A graph line with soft edges and, with [under], a flat fill down to [floor].
void paintSmoothLine(
  Canvas canvas,
  List<Offset> line,
  double width,
  Color color,
  double pixel, {
  Color? under,
  double floor = 0,
}) {
  // A point that repeats has no direction.
  line = [
    for (final (i, p) in line.indexed)
      if (i == 0 || (p - line[i - 1]).distanceSquared > 1e-12) p,
  ];
  if (line.length < 2) return;
  if (under != null) {
    final m = _Mesh(under);
    for (final p in line) {
      m
        ..add(p)
        ..add(Offset(p.dx, floor));
    }
    for (var i = 0; i < line.length - 1; i++) {
      m.quad(2 * i, 2 * i + 2, 2 * i + 3, 2 * i + 1);
    }
    m.draw(canvas);
  }
  final m = _Mesh(color), h = width / 2, half = min(pixel, width) / 2;
  for (var i = 0; i < line.length; i++) {
    final before = i == 0 ? line[1] - line[0] : line[i] - line[i - 1];
    final after = i == line.length - 1 ? before : line[i + 1] - line[i];
    final u = before / before.distance, v = after / after.distance;
    var w = u + v;
    // A line that goes back over itself has no middle direction.
    w = w.distance < 1e-6 ? u : w / w.distance;
    final normal = Offset(-w.dy, w.dx);
    // Sharp peaks stay near the line instead of growing a spike.
    final reach = min(2.0, 1 / max(.2, w.dx * u.dx + w.dy * u.dy));
    m
      ..add(line[i] - normal * (h + half) * reach, faded: true)
      ..add(line[i] - normal * (h - half) * reach)
      ..add(line[i] + normal * (h - half) * reach)
      ..add(line[i] + normal * (h + half) * reach, faded: true);
    if (i > 0) {
      final a = 4 * i - 4, b = 4 * i;
      for (var k = 0; k < 3; k++) {
        m.quad(a + k, b + k, b + k + 1, a + k + 1);
      }
    }
  }
  m.draw(canvas);
}
