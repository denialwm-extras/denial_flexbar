// SPDX-License-Identifier: GPL-3.0-only
/// Pictures that look right where Denial draws without multisampling.
library;

import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// Decodes a photo so that it covers a square of [pixels] device pixels.
/// [ResizeImage] can only fit it inside, and a wide photo would be enlarged
/// again when it is drawn.
class SquareImage extends ResizeImage {
  const SquareImage(super.imageProvider, int pixels)
    : super(
        width: pixels,
        height: pixels,
        policy: ResizeImagePolicy.fit,
        allowUpscaling: true,
      );

  /// The size for a photo of [across] by [down]: never larger than it is.
  static ui.TargetImageSize cover(int across, int down, int pixels) {
    final least = min(across, down);
    if (least <= pixels) return const ui.TargetImageSize();
    final scale = pixels / least;
    return ui.TargetImageSize(
      width: max(1, (across * scale).round()),
      height: max(1, (down * scale).round()),
    );
  }

  @override
  ImageStreamCompleter loadImage(
    ResizeImageKey key,
    ImageDecoderCallback decode,
  ) => super.loadImage(
    key,
    (buffer, {getTargetSize}) => decode(
      buffer,
      getTargetSize: (across, down) => cover(across, down, width!),
    ),
  );
}

/// Draws a picture one pixel past its square on every side. The soft shape that
/// cuts it then never meets the hard edge of the picture, which would leave a
/// thin pale line where the square does not start on a whole pixel.
class PastEdge extends StatelessWidget {
  const PastEdge({super.key, required this.size, required this.child});
  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) => Transform.scale(
    scale: 1 + 2 / (size * MediaQuery.devicePixelRatioOf(context)),
    child: child,
  );
}

/// A filled shape, or its outline when it has a [line] width.
typedef MarkShape = ({Path path, Color color, double line});

/// Draws [shapes], from the area [box], with soft edges.
///
/// A path has no soft edge of its own here, so it is turned into a picture
/// once for each size, by how much of every pixel it covers. The shapes keep
/// their form and their color.
class ShapePicture extends StatefulWidget {
  const ShapePicture({
    super.key,
    required this.size,
    required this.box,
    required this.shapes,
  });
  final Size size;
  final Rect box;
  final List<MarkShape> shapes;

  @override
  State<ShapePicture> createState() => _ShapePictureState();
}

class _ShapePictureState extends State<ShapePicture> {
  ui.Image? _image;
  double _pixel = 1;
  int _turn = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pixel = 1 / MediaQuery.devicePixelRatioOf(context);
    if (_image != null && pixel == _pixel) return;
    _pixel = pixel;
    unawaited(_make());
  }

  @override
  void didUpdateWidget(ShapePicture old) {
    super.didUpdateWidget(old);
    if (old.size != widget.size ||
        old.box != widget.box ||
        !_same(old.shapes, widget.shapes)) {
      unawaited(_make());
    }
  }

  static bool _same(List<MarkShape> a, List<MarkShape> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (final (i, shape) in a.indexed) {
      if (shape != b[i]) return false;
    }
    return true;
  }

  Future<void> _make() async {
    final turn = ++_turn, size = widget.size;
    final width = (size.width / _pixel).ceil(),
        height = (size.height / _pixel).ceil();
    if (width <= 0 || height <= 0) return;
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      coveredPixels(
        widget.shapes,
        widget.box,
        size.width / widget.box.width / _pixel,
        width,
        height,
      ),
      width,
      height,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    final image = await done.future;
    if (!mounted || turn != _turn) return image.dispose();
    setState(() {
      _image?.dispose();
      _image = image;
    });
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: widget.size, painter: _PicturePainter(_image, _pixel));
}

class _PicturePainter extends CustomPainter {
  const _PicturePainter(this.image, this.pixel);
  final ui.Image? image;
  final double pixel;

  @override
  void paint(Canvas canvas, Size size) {
    final image = this.image;
    if (image == null) return;
    final whole = Size(image.width.toDouble(), image.height.toDouble());
    canvas.drawImageRect(
      image,
      Offset.zero & whole,
      Offset.zero & whole * pixel,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(_PicturePainter old) =>
      old.image != image || old.pixel != pixel;
}

/// Rows looked at in each pixel. Along a row the cover is exact.
const _rows = 8;

/// The colors of [shapes], one over the other, as premultiplied RGBA.
/// [scale] is the number of pixels in one unit of [box].
Uint8List coveredPixels(
  List<MarkShape> shapes,
  Rect box,
  double scale,
  int width,
  int height,
) {
  final out = Float64List(4 * width * height);
  final row = Float64List(width);
  for (final (:path, :color, :line) in shapes) {
    final rings = _rings(path, box, scale, line * scale);
    final odd = line == 0 && path.fillType == PathFillType.evenOdd;
    for (var y = 0; y < height; y++) {
      row.fillRange(0, width, 0);
      var any = false;
      for (var part = 0; part < _rows; part++) {
        final at = y + (part + 0.5) / _rows;
        final cuts = <(double, int)>[];
        for (final ring in rings) {
          for (var i = 0; i < ring.length; i++) {
            final a = ring[i], b = ring[(i + 1) % ring.length];
            if ((a.dy <= at) == (b.dy <= at)) continue;
            cuts.add((
              a.dx + (at - a.dy) / (b.dy - a.dy) * (b.dx - a.dx),
              a.dy < b.dy ? 1 : -1,
            ));
          }
        }
        if (cuts.isEmpty) continue;
        any = true;
        cuts.sort((a, b) => a.$1.compareTo(b.$1));
        var turns = 0;
        for (var i = 0; i < cuts.length - 1; i++) {
          turns += odd ? 1 : cuts[i].$2;
          if (odd ? turns.isEven : turns == 0) continue;
          final from = cuts[i].$1.clamp(0.0, width.toDouble());
          final to = cuts[i + 1].$1.clamp(0.0, width.toDouble());
          for (var x = from.floor(); x < to; x++) {
            row[x] += (min(to, x + 1.0) - max(from, x.toDouble())) / _rows;
          }
        }
      }
      if (!any) continue;
      for (var x = 0; x < width; x++) {
        if (row[x] <= 0) continue;
        final cover = min(1.0, row[x]) * color.a, at = 4 * (y * width + x);
        final parts = [color.r, color.g, color.b, 1.0];
        for (var i = 0; i < 4; i++) {
          out[at + i] = out[at + i] * (1 - cover) + parts[i] * cover;
        }
      }
    }
  }
  return Uint8List.fromList([for (final value in out) (value * 255).round()]);
}

/// The closed lines of [path] in pixels, or with [line] those of the stroke
/// along it: one shape for every piece and one round shape for every corner.
List<List<Offset>> _rings(Path path, Rect box, double scale, double line) {
  final rings = <List<Offset>>[];
  for (final metric in path.computeMetrics()) {
    final steps = max(3, (metric.length * scale * 2).ceil());
    rings.add([
      for (var i = 0; i < steps; i++)
        if (metric.getTangentForOffset(metric.length * i / steps)
            case final tangent?)
          (tangent.position - box.topLeft) * scale,
    ]);
  }
  if (line <= 0) return rings;
  final half = line / 2;
  return [
    for (final ring in rings)
      for (final (i, a) in ring.indexed) ...[
        [
          for (var k = 0; k < 12; k++)
            a + Offset.fromDirection(k * pi / 6, half),
        ],
        if (ring[(i + 1) % ring.length] - a case final along
            when along.distance > 1e-9)
          () {
            final across = Offset(-along.dy, along.dx) / along.distance * half;
            return [
              a - across,
              a + along - across,
              a + along + across,
              a + across,
            ];
          }(),
      ],
  ];
}
