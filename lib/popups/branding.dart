// SPDX-License-Identifier: GPL-3.0-only
/// The label at the end of the Media panel, with the two official marks of
/// Denial, neither redrawn nor recolored.
library;

import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../fused_shape.dart';
import '../neighbors.dart';
import '../pictures.dart';
import '../smooth.dart';
import '../state/bars.dart';
import 'parts.dart';

/// The filled shapes of a simple picture.
@immutable
class MarkPicture {
  const MarkPicture(this.box, this.shapes);

  /// Null for a file that this small reader does not know.
  static MarkPicture? tryParse(String svg) {
    try {
      final box = RegExp('viewBox="([^"]+)"')
          .firstMatch(svg)![1]!
          .trim()
          .split(RegExp(r'[\s,]+'))
          .map(double.parse);
      final [left, top, width, height] = box.toList();
      final shapes = [
        for (final path in RegExp('<path[^>]*>').allMatches(svg))
          (
            path: _path(RegExp(r'\sd="([^"]+)"').firstMatch(path[0]!)![1]!),
            color: Color(
              0xff000000 |
                  int.parse(
                    RegExp('fill="#([0-9a-fA-F]{6})"')
                        .firstMatch(path[0]!)![1]!,
                    radix: 16,
                  ),
            ),
            line: 0.0,
          ),
      ];
      if (shapes.isEmpty || width <= 0 || height <= 0) return null;
      return MarkPicture(Rect.fromLTWH(left, top, width, height), shapes);
    } on Object {
      return null;
    }
  }

  static Path _path(String data) {
    final words = RegExp(r'[A-Za-z]|-?(?:\d+\.?\d*|\.\d+)')
        .allMatches(data)
        .map((m) => m[0]!)
        .toList();
    final path = Path();
    var at = 0;
    double next() => double.parse(words[at++]);
    var command = '';
    while (at < words.length) {
      // A command may leave its letter out when it comes again.
      if (RegExp('[A-Za-z]').hasMatch(words[at])) command = words[at++];
      switch (command) {
        case 'M':
          path.moveTo(next(), next());
          command = 'L';
        case 'L':
          path.lineTo(next(), next());
        case 'C':
          path.cubicTo(next(), next(), next(), next(), next(), next());
        case 'Z' || 'z':
          path.close();
          command = '';
        default:
          throw const FormatException();
      }
    }
    return path;
  }

  final Rect box;
  final List<MarkShape> shapes;
}

const _mark = 'packages/denial_flexbar/assets/branding/denial-mark-dark.svg',
    _word = 'packages/denial_flutter_sdk/assets/branding/denial-dark.svg';

/// Either is null when its file is not there.
final brandingProvider =
    FutureProvider<({MarkPicture? mark, MarkPicture? word})>((ref) async {
      Future<MarkPicture?> read(String name) async {
        try {
          return MarkPicture.tryParse(await rootBundle.loadString(name));
        } on Object {
          return null;
        }
      }

      return (mark: await read(_mark), word: await read(_word));
    });

class ExtrasBlock extends ConsumerWidget {
  const ExtrasBlock({super.key});

  /// Below this, its words are hard to read on a white wallpaper.
  static const least = 0.8;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = PopupLook.of(context);
    // The marks are for a dark ground, so a light theme shows its text color.
    final surface = look.colors.surface.withValues(alpha: 1);
    final dark = surface.computeLuminance() < 0.2;
    final back = Color.lerp(
      dark ? surface : look.colors.text,
      Colors.black,
      dark ? 0.55 : 0.35,
    )!;
    final ink = dark ? look.colors.text : surface;
    // Only the ground lets the wallpaper through, never the marks.
    final solid = max(
      least,
      ref.watch(barSettingsProvider.select((s) => popupOpacity(s, look.theme))),
    );
    final pictures = ref.watch(brandingProvider).value;
    final mark = pictures?.mark, word = pictures?.word;
    Widget picture(MarkPicture picture, double width) => ShapePicture(
      size: Size(width, width * picture.box.height / picture.box.width),
      box: picture.box,
      shapes: picture.shapes,
    );
    return Semantics(
      label: 'Denial extras',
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
                  child: Row(
                    children: [
                      if (mark != null) picture(mark, 38),
                      if (mark != null && word != null)
                        const SizedBox(width: 10),
                      if (word != null) picture(word, 94),
                      if (mark != null || word != null) ...[
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 1,
                          height: 26,
                          child: ColoredBox(color: ink.withValues(alpha: 0.28)),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Text(
                        'denial extras',
                        style: look.body.copyWith(
                          fontSize: 14,
                          letterSpacing: 1.2,
                          height: 1.2,
                          color: Color.lerp(ink, back, 0.3),
                        ),
                      ),
                    ],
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
