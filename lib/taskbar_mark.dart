// SPDX-License-Identifier: GPL-3.0-only
/// What stands for a Taskbar where bars and styles are listed. Its name is
/// always beside it, so a screen reader does not hear of it.
library;

import 'package:flutter/widgets.dart';

import 'smooth.dart';

/// Three apps on a thin bar, in one color.
class TaskbarMark extends StatelessWidget {
  const TaskbarMark(this.size, {super.key, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _MarkPainter(color, 1 / MediaQuery.devicePixelRatioOf(context)),
  );
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.color, this.pixel);
  final double pixel;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / 16;
    void box(double x, double y, double width, double height, double radius) =>
        paintSmooth(
          canvas,
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x * unit, y * unit, width * unit, height * unit),
            Radius.circular(radius * unit),
          ),
          color,
          pixel,
        );
    for (final x in [1.0, 6.0, 11.0]) {
      box(x, 4.5, 4, 4, 1.2);
    }
    box(0.5, 10.5, 15, 3, 1.5);
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.color != color || old.pixel != pixel;
}
