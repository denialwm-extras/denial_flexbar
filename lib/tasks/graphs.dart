// SPDX-License-Identifier: GPL-3.0-only
library;

import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../fused_shape.dart';
import '../smooth.dart';
import 'rings.dart';

typedef Line = ({Ring ring, Color color, double width});

/// Lines of readings. The last one is at the right end.
class Lines extends StatelessWidget {
  const Lines(
    this.lines, {
    super.key,
    required this.tick,
    this.top,
    this.grid,
    this.points = Ring.size,
  });
  final List<Line> lines;

  /// Another reading, another tick.
  final int tick;

  /// The value at the top. Null fits what is there.
  final double? top;

  /// The color of the lines behind, when there are any.
  final Color? grid;
  final int points;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.infinite,
      painter: _LinesPainter(
        lines,
        tick,
        top,
        grid,
        points,
        1 / MediaQuery.devicePixelRatioOf(context),
      ),
    ),
  );
}

class _LinesPainter extends CustomPainter {
  _LinesPainter(
    this.lines,
    this.tick,
    this.top,
    this.grid,
    this.points,
    this.pixel,
  );
  final List<Line> lines;
  final int tick, points;
  final double? top;
  final Color? grid;
  final double pixel;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (grid case final color?) {
      final paint = Paint()
        ..color = color
        ..strokeWidth = pixel;
      for (var i = 0; i < 5; i++) {
        final y =
            (i / 4 * (size.height - pixel) / pixel).round() * pixel + pixel / 2;
        canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
      }
    }
    for (final (:ring, :color, :width) in lines) {
      final most = top ?? max(ring.top * 1.25, 1e-9);
      final step = size.width / (points - 1);
      final from = max(0, ring.length - points);
      final room = size.height - width;
      double x(int at) => size.width - (ring.length - 1 - at) * step;
      // Up to a hole, where there was no reading.
      var part = <Offset>[];
      void draw() {
        paintSmoothLine(
          canvas,
          part,
          width,
          color,
          pixel,
          under: grid != null && lines.length == 1
              ? color.withValues(alpha: color.a * 0.14)
              : null,
          floor: size.height,
        );
        part = [];
      }

      for (var at = from; at < ring.length; at++) {
        final value = ring[at];
        if (value.isNaN) {
          draw();
          continue;
        }
        final y = width / 2 + room * (1 - (value / most).clamp(0.0, 1.0));
        part.add(Offset(x(at), y));
      }
      draw();
    }
  }

  @override
  bool shouldRepaint(_LinesPainter old) =>
      old.tick != tick ||
      old.top != top ||
      old.grid != grid ||
      old.lines.length != lines.length ||
      [
        for (final (i, line) in lines.indexed)
          line.color != old.lines[i].color ||
              !identical(line.ring, old.lines[i].ring),
      ].contains(true);
}

/// A ring that fills with a share. It moves in steps, without animation.
class Gauge extends StatelessWidget {
  const Gauge(
    this.share, {
    super.key,
    required this.size,
    required this.color,
    required this.track,
    required this.child,
  });
  final double? share;
  final double size;
  final Color color, track;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      painter: _GaugePainter(
        share ?? 0,
        color,
        track,
        size < 90 ? 6 : 8,
        1 / MediaQuery.devicePixelRatioOf(context),
      ),
      child: Center(child: child),
    ),
  );
}

class _GaugePainter extends CustomPainter {
  _GaugePainter(this.share, this.color, this.track, this.width, this.pixel);
  final double share, width, pixel;
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - width) / 2;
    void arc(double share, Color color) => paintSmoothArc(
      canvas,
      center,
      radius,
      2 * pi * share,
      width,
      color,
      pixel,
    );
    arc(1, track);
    arc(share.clamp(0.0, 1.0), color);
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.share != share || old.color != color || old.track != track;
}
