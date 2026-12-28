// SPDX-License-Identifier: GPL-3.0-only
/// The label at the end of the Media panel: the name of the collection.
library;

import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../fused_shape.dart';
import '../neighbors.dart';
import '../smooth.dart';
import '../state/bars.dart';
import 'parts.dart';

class ExtrasBlock extends ConsumerWidget {
  const ExtrasBlock({super.key});

  /// Below this, its words are hard to read on a white wallpaper.
  static const least = 0.8;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = PopupLook.of(context);
    // The label is dark in a light theme too, which shows its text color.
    final surface = look.colors.surface.withValues(alpha: 1);
    final dark = surface.computeLuminance() < 0.2;
    final back = Color.lerp(
      dark ? surface : look.colors.text,
      Colors.black,
      dark ? 0.55 : 0.35,
    )!;
    final ink = dark ? look.colors.text : surface;
    // Only the ground lets the wallpaper through, never the name.
    final solid = max(
      least,
      ref.watch(barSettingsProvider.select((s) => popupOpacity(s, look.theme))),
    );
    return Semantics(
      label: 'Licorice Plugins',
      container: true,
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: DecoratedBox(
            decoration: SmoothBox(
              borderRadius: BorderRadius.circular(look.card),
              color: back.withValues(alpha: solid),
            ),
            child: CustomPaint(
              painter: _Stitch(
                ink.withValues(alpha: 0.28),
                max(0, look.card - 5),
                1 / MediaQuery.devicePixelRatioOf(context),
              ),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Licorice Plugins',
                    style: look.body.copyWith(
                      fontSize: 14,
                      letterSpacing: 1.2,
                      height: 1.2,
                      color: Color.lerp(ink, back, 0.3),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A thin seam inside the edge.
class _Stitch extends CustomPainter {
  const _Stitch(this.color, this.radius, this.pixel);
  final Color color;
  final double radius, pixel;

  @override
  void paint(Canvas canvas, Size size) {
    final edge = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(5.5),
          Radius.circular(radius),
        ),
      );
    for (final line in edge.computeMetrics()) {
      final stitches = max(1, (line.length / 8).round());
      final step = line.length / stitches;
      for (var i = 0; i < stitches; i++) {
        paintSmoothLine(
          canvas,
          [
            for (var part = 0; part <= 4; part++)
              line.getTangentForOffset((i + part / 4 * 0.55) * step)!.position,
          ],
          1,
          color,
          pixel,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Stitch old) =>
      old.color != color || old.radius != radius || old.pixel != pixel;
}
