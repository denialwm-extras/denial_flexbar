// SPDX-License-Identifier: GPL-3.0-only
library;

import 'package:material_ui/material_ui.dart';

import '../pictures.dart';

/// Three bars of a chart, and the tall one looks at you.
class BuddyIcon extends StatelessWidget {
  const BuddyIcon({
    super.key,
    required this.size,
    required this.color,
    this.around,
  });
  final double size;
  final Color color;

  /// The line around it, when it has no background.
  final Paint? around;

  static const _box = Rect.fromLTWH(0, 0, 16, 16);
  static final _path = () {
    RRect bar(double x, double y, double width) =>
        RRect.fromLTRBR(x, y, x + width, 15, const Radius.circular(1.8));
    final bars = Path()
      ..addRRect(bar(0.5, 9, 3.6))
      ..addRRect(bar(5, 1.5, 6))
      ..addRRect(bar(11.9, 6, 3.6));
    final eyes = Path();
    for (final x in const [6.75, 9.25]) {
      eyes.addOval(
        Rect.fromCenter(center: Offset(x, 5.2), width: 1.5, height: 1.9),
      );
    }
    return Path.combine(PathOperation.difference, bars, eyes);
  }();

  @override
  Widget build(BuildContext context) => ShapePicture(
    size: Size.square(size),
    box: _box,
    shapes: [
      if (around case final around?)
        (
          path: _path,
          color: around.color,
          line: around.strokeWidth * _box.width / size,
        ),
      (path: _path, color: color, line: 0),
    ],
  );
}
